# frozen_string_literal: true

require "net/http"
require "json"

module Salesforce
  class AuthClient
    CACHE_KEY = "salesforce:oauth2:access_token"
    TOKEN_TTL = 45.minutes
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 15

    def initialize(
      instance_url: ENV["SALESFORCE_INSTANCE_URL"],
      client_id: ENV["SALESFORCE_CLIENT_ID"],
      client_secret: ENV["SALESFORCE_CLIENT_SECRET"],
      cache: Rails.cache,
      http_factory: nil
    )
      @instance_url  = instance_url.to_s.strip.chomp("/")
      @client_id     = client_id.to_s.strip
      @client_secret = client_secret.to_s.strip
      @cache         = cache
      @http_factory  = http_factory || ->(host, port) { Net::HTTP.new(host, port) }
    end

    def access_token(force_refresh: false)
      validate_credentials!

      @cache.delete(CACHE_KEY) if force_refresh

      @cache.fetch(CACHE_KEY, expires_in: TOKEN_TTL) do
        request_new_token
      end
    end

    def instance_url
      validate_credentials!
      @instance_url
    end

    private

    def validate_credentials!
      missing = []
      missing << "SALESFORCE_INSTANCE_URL" if @instance_url.blank?
      missing << "SALESFORCE_CLIENT_ID" if @client_id.blank?
      missing << "SALESFORCE_CLIENT_SECRET" if @client_secret.blank?
      return if missing.empty?

      raise AuthError, "Missing Salesforce configuration: #{missing.join(', ')}"
    end

    def request_new_token
      uri = URI("#{@instance_url}/services/oauth2/token")
      http = @http_factory.call(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT

      request = Net::HTTP::Post.new(uri.request_uri)
      request.set_form_data(
        grant_type: "client_credentials",
        client_id: @client_id,
        client_secret: @client_secret
      )

      response = http.request(request)
      body = parse_json(response.body)

      unless response.is_a?(Net::HTTPSuccess) && body["access_token"].present?
        message = body["error_description"] || body["error"] || "HTTP #{response.code}"
        raise AuthError, "Salesforce authentication failed: #{message}"
      end

      body["access_token"]
    rescue SocketError, Timeout::Error, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError => e
      raise AuthError, "Unable to reach Salesforce OAuth server: #{e.message}"
    end

    def parse_json(raw)
      JSON.parse(raw.to_s)
    rescue JSON::ParserError
      {}
    end
  end
end
