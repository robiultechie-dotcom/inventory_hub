# frozen_string_literal: true

require "test_helper"

module Salesforce
  class AuthClientTest < ActiveSupport::TestCase
    class FakeHttp
      attr_accessor :use_ssl, :open_timeout, :read_timeout
      attr_reader :requests

      def initialize(responses)
        @responses = responses
        @requests = []
      end

      def request(req)
        @requests << req
        @responses.shift
      end
    end

    def build_response(klass, code, body_hash)
      res = klass.new("1.1", code.to_s, "")
      res.instance_variable_set(:@body, JSON.generate(body_hash))
      res.instance_variable_set(:@read, true)
      res
    end

    test "fetches and caches OAuth2 access token using client credentials flow" do
      memory_cache = ActiveSupport::Cache::MemoryStore.new
      ok_response = build_response(Net::HTTPOK, 200, { access_token: "sf_token_123" })
      fake_http = FakeHttp.new([ ok_response ])

      client = AuthClient.new(
        instance_url: "https://example.my.salesforce.com/",
        client_id: "test_client_id",
        client_secret: "test_client_secret",
        cache: memory_cache,
        http_factory: ->(_host, _port) { fake_http }
      )

      first_token = client.access_token
      second_token = client.access_token

      assert_equal "sf_token_123", first_token
      assert_equal "sf_token_123", second_token
      assert_equal 1, fake_http.requests.size
      assert_includes fake_http.requests.first.body, "grant_type=client_credentials"
    end

    test "raises AuthError when required credentials are missing" do
      client = AuthClient.new(instance_url: "", client_id: "", client_secret: "")

      error = assert_raises(AuthError) { client.access_token }
      assert_includes error.message, "Missing Salesforce configuration"
    end

    test "raises AuthError when Salesforce rejects authentication" do
      memory_cache = ActiveSupport::Cache::MemoryStore.new
      bad_response = build_response(
        Net::HTTPBadRequest,
        400,
        { error: "invalid_grant", error_description: "authentication failure" }
      )
      fake_http = FakeHttp.new([ bad_response ])

      client = AuthClient.new(
        instance_url: "https://example.my.salesforce.com",
        client_id: "bad_id",
        client_secret: "bad_secret",
        cache: memory_cache,
        http_factory: ->(_host, _port) { fake_http }
      )

      error = assert_raises(AuthError) { client.access_token }
      assert_includes error.message, "authentication failure"
    end
  end
end
