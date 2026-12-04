# frozen_string_literal: true

module Api
  module V1
    class BaseController < ActionController::API
      before_action :set_security_headers
      before_action :authenticate_inventory_token!

      attr_reader :current_inventory

      private

      def set_security_headers
        response.set_header("Cache-Control", "no-store")
        response.set_header("X-Content-Type-Options", "nosniff")
      end

      def authenticate_inventory_token!
        token = extract_api_token
        @current_inventory = Inventory.includes(:category, :creator, :tags, :custom_fields)
                                      .find_by_api_token(token)
        return if @current_inventory

        render_error(
          status: :unauthorized,
          code: "unauthorized",
          message: "A valid inventory API token is required in the Authorization: Bearer header."
        )
      end

      def extract_api_token
        auth_header = request.headers["Authorization"].to_s
        return Regexp.last_match(1).strip if auth_header.match(/\ABearer\s+(.+)\z/i)

        request.headers["X-API-Token"].to_s.strip.presence
      end

      def render_error(status:, code:, message:)
        render json: {
          error: {
            code: code,
            message: message
          }
        }, status: status
      end
    end
  end
end
