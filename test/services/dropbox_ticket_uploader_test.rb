# frozen_string_literal: true

require "test_helper"

class DropboxTicketUploaderTest < ActiveSupport::TestCase
  test "refreshes OAuth token and uploads pretty JSON payload to Dropbox" do
    captured_requests = []
    uploader = DropboxTicketUploader.new(
      app_key: "demo_key",
      app_secret: "demo_secret",
      refresh_token: "demo_refresh_token",
      folder_path: "support_tickets/"
    )

    uploader.define_singleton_method(:perform_https_request) do |uri, request|
      captured_requests << { uri: uri, request: request }
      if uri == DropboxTicketUploader::TOKEN_URI
        DropboxTicketUploaderTest.build_http_response(
          Net::HTTPOK,
          200,
          JSON.generate(access_token: "fresh_access_token")
        )
      else
        DropboxTicketUploaderTest.build_http_response(
          Net::HTTPOK,
          200,
          JSON.generate(id: "id:abc123", name: "ticket.json", path_display: "/support_tickets/ticket.json")
        )
      end
    end

    payload = {
      reported_by: "MD Robiul Islam",
      inventory: "Oscilloscope Lab",
      link: "https://inventory-hub.example.com/inventories/1",
      summary: "Test support issue",
      priority: "High",
      admin_emails: [ "admin@example.com" ]
    }

    result = uploader.upload_json(payload)

    assert_equal 2, captured_requests.size

    token_req = captured_requests.first[:request]
    assert_includes token_req.body, "grant_type=refresh_token"
    assert_includes token_req.body, "refresh_token=demo_refresh_token"
    assert token_req["Authorization"].start_with?("Basic ")

    upload_req = captured_requests.second[:request]
    assert_equal "Bearer fresh_access_token", upload_req["Authorization"]
    assert_equal "application/octet-stream", upload_req["Content-Type"]

    api_arg = JSON.parse(upload_req["Dropbox-API-Arg"])
    assert_match(%r{\A/support_tickets/ticket-\d{8}-\d{6}-[0-9a-f]{8}\.json\z}, api_arg["path"])
    assert_equal "add", api_arg["mode"]
    assert_equal true, api_arg["autorename"]

    uploaded_json = JSON.parse(upload_req.body)
    assert_equal "MD Robiul Islam", uploaded_json["reported_by"]
    assert_equal "High", uploaded_json["priority"]
    assert_equal [ "admin@example.com" ], uploaded_json["admin_emails"]

    assert_equal "id:abc123", result[:id]
    assert_equal "/support_tickets/ticket.json", result[:path]
  end

  test "uses direct access token when refresh credentials are not provided" do
    captured_requests = []
    uploader = DropboxTicketUploader.new(
      app_key: "",
      app_secret: "",
      refresh_token: "",
      access_token: "direct_bearer_token",
      folder_path: "/custom_folder"
    )

    uploader.define_singleton_method(:perform_https_request) do |uri, request|
      captured_requests << { uri: uri, request: request }
      DropboxTicketUploaderTest.build_http_response(
        Net::HTTPOK,
        200,
        JSON.generate(id: "id:direct", name: "ticket.json", path_display: "/custom_folder/ticket.json")
      )
    end

    result = uploader.upload_json({ summary: "Direct upload check" })

    assert_equal 1, captured_requests.size
    assert_equal DropboxTicketUploader::UPLOAD_URI, captured_requests.first[:uri]
    assert_equal "Bearer direct_bearer_token", captured_requests.first[:request]["Authorization"]
    assert_equal "/custom_folder/ticket.json", result[:path]
  end

  test "raises UploadError when no Dropbox credentials are configured" do
    uploader = DropboxTicketUploader.new(
      app_key: "",
      app_secret: "",
      refresh_token: "",
      access_token: ""
    )

    error = assert_raises(DropboxTicketUploader::UploadError) do
      uploader.upload_json({ summary: "Should fail" })
    end
    assert_includes error.message, "not configured"
  end

  test "raises UploadError when Dropbox API returns an error status" do
    uploader = DropboxTicketUploader.new(
      app_key: "",
      app_secret: "",
      refresh_token: "",
      access_token: "expired_token"
    )

    uploader.define_singleton_method(:perform_https_request) do |_uri, _request|
      DropboxTicketUploaderTest.build_http_response(
        Net::HTTPUnauthorized,
        401,
        JSON.generate(error_summary: "expired_access_token/...")
      )
    end

    error = assert_raises(DropboxTicketUploader::UploadError) do
      uploader.upload_json({ summary: "Unauthorized attempt" })
    end
    assert_includes error.message, "expired_access_token"
  end

  def self.build_http_response(klass, code, body)
    res = klass.new("1.1", code.to_s, "Status")
    res.instance_variable_set(:@body, body)
    res.instance_variable_set(:@read, true)
    res
  end
end
