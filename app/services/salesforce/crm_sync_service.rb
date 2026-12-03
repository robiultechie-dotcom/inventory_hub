# frozen_string_literal: true

require "net/http"
require "json"

module Salesforce
  class CrmSyncService
    API_VERSION = ENV.fetch("SALESFORCE_API_VERSION", "v62.0")
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 20

    Result = Struct.new(:account_id, :contact_id, :instance_url, keyword_init: true)

    def initialize(user:, attributes:, auth_client: AuthClient.new, http_factory: nil)
      @user         = user
      @attributes   = attributes.to_h.with_indifferent_access
      @auth_client  = auth_client
      @http_factory = http_factory || ->(host, port) { Net::HTTP.new(host, port) }
    end

    def call
      payload = build_composite_payload
      response_body = execute_composite_request(payload)
      extract_ids_and_persist!(response_body)
    end

    private

    def build_composite_payload
      first_name, last_name = split_name(@user.name)

      account_body = {
        Name: @attributes[:company_name].to_s.strip,
        Industry: @attributes[:industry].presence,
        Phone: @attributes[:phone].presence,
        Website: normalized_website(@attributes[:website]),
        Description: @attributes[:notes].presence
      }.compact

      contact_body = {
        FirstName: first_name,
        LastName: last_name,
        Email: @user.email,
        Phone: @attributes[:phone].presence,
        Title: @attributes[:job_title].presence,
        Department: @attributes[:department].presence,
        Description: @attributes[:notes].presence,
        AccountId: "@{NewAccount.id}"
      }.compact

      {
        allOrNone: true,
        compositeRequest: [
          {
            method: "POST",
            url: "/services/data/#{API_VERSION}/sobjects/Account",
            referenceId: "NewAccount",
            body: account_body
          },
          {
            method: "POST",
            url: "/services/data/#{API_VERSION}/sobjects/Contact",
            referenceId: "NewContact",
            body: contact_body
          }
        ]
      }
    end

    def execute_composite_request(payload, retried: false)
      token = @auth_client.access_token(force_refresh: retried)
      uri = URI("#{@auth_client.instance_url}/services/data/#{API_VERSION}/composite")

      http = @http_factory.call(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT

      request = Net::HTTP::Post.new(uri.request_uri)
      request["Authorization"] = "Bearer #{token}"
      request["Content-Type"] = "application/json"
      request["Accept"] = "application/json"
      request.body = JSON.generate(payload)

      response = http.request(request)

      if response.code == "401" && !retried
        return execute_composite_request(payload, retried: true)
      end

      body = parse_json(response.body)

      unless response.is_a?(Net::HTTPSuccess)
        raise ApiError, extract_error_message(body, response.code)
      end

      body
    rescue SocketError, Timeout::Error, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError => e
      raise ApiError, "Salesforce network error: #{e.message}"
    end

    def extract_ids_and_persist!(body)
      responses = Array(body["compositeResponse"])
      account_res = responses.find { |r| r["referenceId"] == "NewAccount" }
      contact_res = responses.find { |r| r["referenceId"] == "NewContact" }

      failed = responses.find { |r| !r["httpStatusCode"].to_i.between?(200, 299) }
      if failed
        raise ApiError, extract_error_message(failed["body"], failed["httpStatusCode"])
      end

      account_id = account_res&.dig("body", "id")
      contact_id = contact_res&.dig("body", "id")

      if account_id.blank? || contact_id.blank?
        raise ApiError, "Salesforce did not return Account and Contact IDs."
      end

      @user.update!(
        salesforce_account_id: account_id,
        salesforce_contact_id: contact_id,
        salesforce_synced_at: Time.current
      )

      Result.new(
        account_id: account_id,
        contact_id: contact_id,
        instance_url: @auth_client.instance_url
      )
    end

    def split_name(full_name)
      parts = full_name.to_s.strip.split(/\s+/)
      return [ nil, "User" ] if parts.empty?
      return [ nil, parts.first ] if parts.length == 1

      [ parts[0..-2].join(" "), parts.last ]
    end

    def normalized_website(raw)
      value = raw.to_s.strip
      return nil if value.blank?
      return value if value.match?(/\Ahttps?:\/\//i)

      "https://#{value}"
    end

    def extract_error_message(body, status_code)
      if body.is_a?(Array) && body.first.is_a?(Hash)
        body.first["message"] || "Salesforce error (HTTP #{status_code})"
      elsif body.is_a?(Hash)
        body["message"] || body["error_description"] || "Salesforce error (HTTP #{status_code})"
      else
        "Salesforce error (HTTP #{status_code})"
      end
    end

    def parse_json(raw)
      JSON.parse(raw.to_s)
    rescue JSON::ParserError
      {}
    end
  end
end
