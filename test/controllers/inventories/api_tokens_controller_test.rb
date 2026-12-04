# frozen_string_literal: true

require "test_helper"

module Inventories
  class ApiTokensControllerTest < ActionDispatch::IntegrationTest
    setup do
      token = SecureRandom.hex(6)
      @owner = create_confirmed_user(name: "Token Owner", email: "tok.owner.#{token}@example.com")
      @other = create_confirmed_user(name: "Other User", email: "tok.other.#{token}@example.com")
      @admin = create_confirmed_user(name: "Admin User", email: "tok.admin.#{token}@example.com", admin: true)
      @category = Category.first || Category.create!(name: "Equipment")
      @inventory = Inventory.create!(
        title: "Token Managed Inventory",
        category: @category,
        creator: @owner
      )
    end

    test "rejects unauthenticated token generation" do
      post inventory_api_token_path(@inventory), as: :json

      assert_includes [ 302, 401 ], response.status
      assert_nil @inventory.reload.api_token
    end

    test "forbids non-owner non-admin users from managing tokens" do
      sign_in_as(@other)

      post inventory_api_token_path(@inventory), as: :json
      assert_response :forbidden
      assert_nil @inventory.reload.api_token
    end

    test "allows owner to generate, rotate, and revoke api token" do
      sign_in_as(@owner)

      post inventory_api_token_path(@inventory), as: :json
      assert_response :ok
      first_token = JSON.parse(response.body)["api_token"]
      assert first_token.start_with?(Inventory::API_TOKEN_PREFIX)
      assert_equal first_token, @inventory.reload.api_token

      post inventory_api_token_path(@inventory), as: :json
      assert_response :ok
      second_token = JSON.parse(response.body)["api_token"]
      assert_not_equal first_token, second_token
      assert_equal second_token, @inventory.reload.api_token

      delete inventory_api_token_path(@inventory), as: :json
      assert_response :ok
      assert_nil @inventory.reload.api_token
    end

    test "allows admin to generate api token for another user's inventory" do
      sign_in_as(@admin)

      post inventory_api_token_path(@inventory), as: :json
      assert_response :ok
      assert @inventory.reload.api_token_active?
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

    def sign_in_as(user)
      post sign_in_path, params: {
        auth_mode: "email_login",
        email: user.email,
        password: "SecurePass123!"
      }
    end
  end
end
