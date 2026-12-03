# frozen_string_literal: true

require "test_helper"

module Salesforce
  class CrmSyncServiceTest < ActiveSupport::TestCase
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

    class FakeAuthClient
      attr_reader :refresh_flags

      def initialize
        @refresh_flags = []
      end

      def access_token(force_refresh: false)
        @refresh_flags << force_refresh
        force_refresh ? "fresh_token_456" : "initial_token_123"
      end

      def instance_url
        "https://example.my.salesforce.com"
      end
    end

    def build_response(klass, code, body_hash)
      res = klass.new("1.1", code.to_s, "")
      res.instance_variable_set(:@body, JSON.generate(body_hash))
      res.instance_variable_set(:@read, true)
      res
    end

    setup do
      @user = User.create!(
        name: "Md Robiul Islam",
        email: "sf.sync.#{SecureRandom.hex(6)}@example.com"
      )
    end

    test "creates Account and linked Contact atomically via Composite API and persists IDs" do
      composite_ok = build_response(Net::HTTPOK, 200, {
        compositeResponse: [
          { referenceId: "NewAccount", httpStatusCode: 201, body: { id: "001000000000001AAA" } },
          { referenceId: "NewContact", httpStatusCode: 201, body: { id: "003000000000002AAA" } }
        ]
      })
      fake_http = FakeHttp.new([ composite_ok ])
      fake_auth = FakeAuthClient.new

      result = CrmSyncService.new(
        user: @user,
        attributes: {
          company_name: "InventoryHub Solutions",
          industry: "Technology",
          job_title: "Lead Engineer",
          phone: "+1-555-0100",
          website: "inventoryhub.example.com",
          notes: "VIP customer"
        },
        auth_client: fake_auth,
        http_factory: ->(_host, _port) { fake_http }
      ).call

      assert_equal "001000000000001AAA", result.account_id
      assert_equal "003000000000002AAA", result.contact_id

      @user.reload
      assert @user.salesforce_synced?
      assert_equal "001000000000001AAA", @user.salesforce_account_id
      assert_equal "003000000000002AAA", @user.salesforce_contact_id
      assert_not_nil @user.salesforce_synced_at

      payload = JSON.parse(fake_http.requests.first.body)
      assert_equal true, payload["allOrNone"]
      assert_equal "https://inventoryhub.example.com", payload["compositeRequest"][0]["body"]["Website"]
      assert_equal "@{NewAccount.id}", payload["compositeRequest"][1]["body"]["AccountId"]
      assert_equal "Md Robiul", payload["compositeRequest"][1]["body"]["FirstName"]
      assert_equal "Islam", payload["compositeRequest"][1]["body"]["LastName"]
    end

    test "retries once with refreshed token on HTTP 401" do
      unauthorized = build_response(Net::HTTPUnauthorized, 401, [ { message: "Session expired" } ])
      composite_ok = build_response(Net::HTTPOK, 200, {
        compositeResponse: [
          { referenceId: "NewAccount", httpStatusCode: 201, body: { id: "001000000000003AAA" } },
          { referenceId: "NewContact", httpStatusCode: 201, body: { id: "003000000000004AAA" } }
        ]
      })
      fake_http = FakeHttp.new([ unauthorized, composite_ok ])
      fake_auth = FakeAuthClient.new

      result = CrmSyncService.new(
        user: @user,
        attributes: { company_name: "Retry Corp" },
        auth_client: fake_auth,
        http_factory: ->(_host, _port) { fake_http }
      ).call

      assert_equal "001000000000003AAA", result.account_id
      assert_equal [ false, true ], fake_auth.refresh_flags
    end

    test "raises ApiError and does not persist IDs when Composite API sub-request fails" do
      composite_failed = build_response(Net::HTTPOK, 200, {
        compositeResponse: [
          { referenceId: "NewAccount", httpStatusCode: 400, body: [ { message: "Required fields are missing: [Name]" } ] },
          { referenceId: "NewContact", httpStatusCode: 400, body: [ { message: "Transaction rolled back" } ] }
        ]
      })
      fake_http = FakeHttp.new([ composite_failed ])

      error = assert_raises(ApiError) do
        CrmSyncService.new(
          user: @user,
          attributes: { company_name: "" },
          auth_client: FakeAuthClient.new,
          http_factory: ->(_host, _port) { fake_http }
        ).call
      end

      assert_includes error.message, "Required fields are missing"
      @user.reload
      assert_not @user.salesforce_synced?
    end
  end
end
