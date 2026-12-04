# frozen_string_literal: true

require "test_helper"

module Api
  module V1
    class InventorySummariesControllerTest < ActionDispatch::IntegrationTest
      setup do
        token = SecureRandom.hex(6)
        @owner = create_confirmed_user(name: "API Owner", email: "api.owner.#{token}@example.com")
        @category = Category.first || Category.create!(name: "Equipment")
        @inventory = Inventory.create!(
          title: "Warehouse Assets",
          description: "ERP synced assets",
          category: @category,
          creator: @owner
        )
        @api_token = @inventory.regenerate_api_token!
      end

      test "returns 401 when token is missing" do
        get api_v1_inventory_summary_path, as: :json

        assert_response :unauthorized
        body = JSON.parse(response.body)
        assert_equal "unauthorized", body.dig("error", "code")
      end

      test "returns 401 when token is passed only in query string" do
        get api_v1_inventory_summary_path(token: @api_token), as: :json

        assert_response :unauthorized
      end

      test "returns 401 when token is invalid or revoked" do
        get api_v1_inventory_summary_path,
            headers: { "Authorization" => "Bearer invhub_invalid_token" },
            as: :json
        assert_response :unauthorized

        @inventory.revoke_api_token!
        get api_v1_inventory_summary_path,
            headers: { "Authorization" => "Bearer #{@api_token}" },
            as: :json
        assert_response :unauthorized
      end

      test "returns aggregated payload with Bearer token and security headers" do
        get api_v1_inventory_summary_path,
            headers: { "Authorization" => "Bearer #{@api_token}" },
            as: :json

        assert_response :ok
        assert_equal "no-store", response.headers["Cache-Control"]
        assert_equal "nosniff", response.headers["X-Content-Type-Options"]

        body = JSON.parse(response.body)
        assert_equal "1.0", body["api_version"]
        assert_equal @inventory.id, body.dig("inventory", "id")
        assert_equal "Warehouse Assets", body.dig("inventory", "title")
        assert_equal 0, body.dig("summary", "total_items")
      end

      test "accepts X-API-Token fallback header" do
        get api_v1_inventory_summary_path,
            headers: { "X-API-Token" => @api_token },
            as: :json

        assert_response :ok
      end

      private

      def create_confirmed_user(name:, email:, admin: false)
        user = User.new(
          name: name,
          email: email,
          provider: "email",
          uid: "confirmed:#{SecureRandom.hex(8)}",
          admin: admin
        )
        user.password = "SecurePass123!"
        user.save!
        user
      end
    end
  end
end
