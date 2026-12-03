# frozen_string_literal: true

require "net/http"
require "uri"
require "json"
require "openssl"
require "securerandom"

class DropboxTicketUploader
  class UploadError < StandardError; end

  TOKEN_URI = URI("https://api.dropboxapi.com/oauth2/token").freeze
  UPLOAD_URI = URI("https://content.dropboxapi.com/2/files/upload").freeze
  DEFAULT_FOLDER = "/support_tickets"

  def initialize(
    app_key: ENV["DROPBOX_APP_KEY"],
    app_secret: ENV["DROPBOX_APP_SECRET"],
    refresh_token: ENV["DROPBOX_REFRESH_TOKEN"],
    access_token: ENV["DROPBOX_ACCESS_TOKEN"],
    folder_path: ENV["DROPBOX_FOLDER_PATH"]
  )
    @app_key = app_key.to_s.strip
    @app_secret = app_secret.to_s.strip
    @refresh_token = refresh_token.to_s.strip
    @access_token = access_token.to_s.strip
    @folder_path = normalize_folder_path(folder_path)
  end

  def upload_json(payload)
    token = resolve_access_token!
    filename = build_filename
    dropbox_path = "#{@folder_path}/#{filename}"
    json_body = JSON.pretty_generate(payload)

    request = Net::HTTP::Post.new(UPLOAD_URI.request_uri)
    request["Authorization"] = "Bearer #{token}"
    request["Content-Type"] = "application/octet-stream"
    request["Dropbox-API-Arg"] = JSON.generate(
      path: dropbox_path,
      mode: "add",
      autorename: true,
      mute: false
    )
    request.body = json_body.encode("UTF-8")

    response = perform_https_request(UPLOAD_URI, request)
    parse_upload_response!(response, dropbox_path)
  end

  private

  def resolve_access_token!
    if @app_key.present? && @app_secret.present? && @refresh_token.present?
      return fetch_refreshed_token!
    end

    return @access_token if @access_token.present?

    raise UploadError, "Dropbox integration is not configured on the server."
  end

  def fetch_refreshed_token!
    request = Net::HTTP::Post.new(TOKEN_URI.request_uri)
    request.basic_auth(@app_key, @app_secret)
    request["Accept"] = "application/json"
    request.set_form_data(
      grant_type: "refresh_token",
      refresh_token: @refresh_token
    )

    response = perform_https_request(TOKEN_URI, request)
    data = JSON.parse(response.body.to_s)

    if response.is_a?(Net::HTTPSuccess) && data["access_token"].present?
      return data["access_token"]
    end

    detail = data["error_description"] || data["error"] || "HTTP #{response.code}"
    raise UploadError, "Dropbox token refresh failed: #{detail}"
  rescue JSON::ParserError
    raise UploadError, "Dropbox token endpoint returned an invalid response (HTTP #{response.code})."
  end

  def parse_upload_response!(response, fallback_path)
    data = JSON.parse(response.body.to_s)

    if response.is_a?(Net::HTTPSuccess)
      return {
        id: data["id"],
        name: data["name"],
        path: data["path_display"] || fallback_path
      }
    end

    summary = data["error_summary"] || "HTTP #{response.code}"
    raise UploadError, "Dropbox upload failed: #{summary}"
  rescue JSON::ParserError
    raise UploadError, "Dropbox upload returned non-JSON response (HTTP #{response.code})."
  end

  def perform_https_request(uri, request)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.open_timeout = 10
    http.read_timeout = 20

    store = OpenSSL::X509::Store.new
    store.set_default_paths
    http.verify_mode = OpenSSL::SSL::VERIFY_PEER
    http.cert_store = store

    http.request(request)
  rescue SocketError, Timeout::Error, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError => e
    raise UploadError, "Network error while contacting Dropbox: #{e.message}"
  end

  def build_filename
    stamp = Time.current.utc.strftime("%Y%m%d-%H%M%S")
    "ticket-#{stamp}-#{SecureRandom.hex(4)}.json"
  end

  def normalize_folder_path(raw)
    cleaned = raw.to_s.strip
    return DEFAULT_FOLDER if cleaned.blank?

    cleaned = "/#{cleaned}" unless cleaned.start_with?("/")
    cleaned.chomp("/")
  end
end
