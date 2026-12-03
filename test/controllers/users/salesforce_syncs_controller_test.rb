# frozen_string_literal: true

require "test_helper"

module Users
  class SalesforceSyncsControllerTest < ActionDispatch::IntegrationTest
    SYNC_MUTEX = Mutex.new

    FakeSuccessService = Struct.new(:user, :attributes, keyword_init: true) do
      def call
        Salesforce::CrmSyncService::Result.new(
          account_id: "001000000000010AAA",
          contact_id: "003000000000020AAA",
          instance_url: "https://example.my.salesforce.com"
        )
      end
    end

    FakeErrorService = Struct.new(:user, :attributes, keyword_init: true) do
      def call
        raise Salesforce::ApiError, "Salesforce API unavailable"
      end
    end

    setup do
      token = SecureRandom.hex(6)
      @owner = create_confirmed_user(name: "Owner User", email: "sf.owner.#{token}@example.com")
      @other = create_confirmed_user(name: "Other User", email: "sf.other.#{token}@example.com")
      @admin = create_confirmed_user(name: "Admin User", email: "sf.admin.#{token}@example.com", admin: true)
    end

    test "rejects unauthenticated sync request" do
      post user_salesforce_sync_path(@owner),
           params: { salesforce_sync: { company_name: "Acme Corp" } },
           as: :json

      assert_includes [ 302, 401 ], response.status
    end

    test "forbids another regular user from syncing someone else's profile" do
      sign_in_as(@other)

      post user_salesforce_sync_path(@owner),
           params: { salesforce_sync: { company_name: "Acme Corp" } },
           as: :json

      assert_response :forbidden
      assert_includes response.parsed_body["error"], "not authorized"
    end

    test "returns unprocessable entity when company_name is blank" do
      sign_in_as(@owner)

      post user_salesforce_sync_path(@owner),
           params: { salesforce_sync: { company_name: "   " } },
           as: :json

      assert_response :unprocessable_entity
      assert_includes response.parsed_body["error"], "required"
    end

    test "allows profile owner to sync own profile" do
      sign_in_as(@owner)

      with_sync_service(FakeSuccessService) do
        post user_salesforce_sync_path(@owner),
             params: { salesforce_sync: { company_name: "InventoryHub LLC", industry: "Technology" } },
             as: :json
      end

      assert_response :ok
      assert_equal "synced", response.parsed_body["status"]
      assert_equal "001000000000010AAA", response.parsed_body["account_id"]
      assert_equal "003000000000020AAA", response.parsed_body["contact_id"]
    end

    test "allows admin to sync another user's profile" do
      sign_in_as(@admin)

      with_sync_service(FakeSuccessService) do
        post user_salesforce_sync_path(@owner),
             params: { salesforce_sync: { company_name: "Admin Managed Corp" } },
             as: :json
      end

      assert_response :ok
      assert_equal "synced", response.parsed_body["status"]
    end

    test "returns unprocessable entity when Salesforce service raises ApiError" do
      sign_in_as(@owner)

      with_sync_service(FakeErrorService) do
        post user_salesforce_sync_path(@owner),
             params: { salesforce_sync: { company_name: "Failing Corp" } },
             as: :json
      end

      assert_response :unprocessable_entity
      assert_includes response.parsed_body["error"], "Salesforce API unavailable"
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

    def with_sync_service(fake_class)
      SYNC_MUTEX.synchronize do
        original = Users::SalesforceSyncsController.crm_sync_service_class
        Users::SalesforceSyncsController.crm_sync_service_class = fake_class
        yield
      ensure
        Users::SalesforceSyncsController.crm_sync_service_class = original
      end
    end
  end
end
