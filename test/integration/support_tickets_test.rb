# frozen_string_literal: true

require "test_helper"

class SupportTicketsTest < ActionDispatch::IntegrationTest
  STUB_LOCK = Mutex.new

  setup do
    @category = Category.create!(name: "Support Category #{SecureRandom.hex(4)}")
    @user = User.create!(
      name: "Ticket Reporter",
      email: "reporter-#{SecureRandom.hex(4)}@example.com",
      provider: "email",
      uid: "unconfirmed:reporter-#{SecureRandom.hex(4)}",
      password: "Password123!"
    )
    @active_admin = User.create!(
      name: "Active Admin",
      email: "active-admin-#{SecureRandom.hex(4)}@example.com",
      provider: "email",
      uid: "confirmed:active-admin-#{SecureRandom.hex(4)}",
      password: "Password123!",
      admin: true,
      blocked: false
    )
    @blocked_admin = User.create!(
      name: "Blocked Admin",
      email: "blocked-admin-#{SecureRandom.hex(4)}@example.com",
      provider: "email",
      uid: "confirmed:blocked-admin-#{SecureRandom.hex(4)}",
      password: "Password123!",
      admin: true,
      blocked: true
    )
    @inventory = Inventory.create!(
      title: "Telemetry Sensors Registry",
      description: "Lab hardware",
      category: @category,
      creator: @user
    )
  end

  test "guest cannot submit support ticket and sees modal trigger in footer" do
    get root_path
    assert_response :success
    assert_includes response.body, "createSupportTicketBtn"

    post support_tickets_path, params: {
      support_ticket: { summary: "Guest issue", priority: "High" }
    }
    assert_redirected_to root_path
    assert_equal I18n.t("flashes.auth_required"), flash[:alert]
  end

  test "authenticated user submits ticket with inventory context and active admin emails" do
    sign_in_via_confirmation(@user)
    captured_payload = nil

    fake_uploader = Object.new
    fake_uploader.define_singleton_method(:upload_json) do |payload|
      captured_payload = payload
      { id: "id:test", name: "ticket.json", path: "/support_tickets/ticket.json" }
    end

    with_thread_safe_uploader(fake_uploader) do
      post support_tickets_path,
           params: {
             support_ticket: {
               summary: "Export fails on custom regex field",
               priority: "High",
               inventory_id: @inventory.id,
               source_link: "https://inventory-hub.example.com/inventories/#{@inventory.id}"
             }
           },
           headers: { "HTTP_REFERER" => inventory_url(@inventory) }
    end

    assert_redirected_to inventory_url(@inventory)
    assert_equal I18n.t("flashes.ticket_created"), flash[:notice]
    assert_not_nil captured_payload
    assert_equal @user.name, captured_payload[:reported_by]
    assert_equal @user.email, captured_payload[:reported_by_email]
    assert_equal @inventory.title, captured_payload[:inventory]
    assert_equal "https://inventory-hub.example.com/inventories/#{@inventory.id}", captured_payload[:link]
    assert_equal "Export fails on custom regex field", captured_payload[:summary]
    assert_equal "High", captured_payload[:priority]
    assert_includes captured_payload[:admin_emails], @active_admin.email
    assert_not_includes captured_payload[:admin_emails], @blocked_admin.email
    assert_not_includes captured_payload[:admin_emails], @user.email
    assert captured_payload[:created_at].present?
  end

  test "defaults inventory to N/A and sanitizes unsafe source link" do
    sign_in_via_confirmation(@user)
    captured_payload = nil

    fake_uploader = Object.new
    fake_uploader.define_singleton_method(:upload_json) do |payload|
      captured_payload = payload
      { id: "id:test2", name: "ticket2.json", path: "/support_tickets/ticket2.json" }
    end

    with_thread_safe_uploader(fake_uploader) do
      post support_tickets_path, params: {
        support_ticket: {
          summary: "General dashboard feedback",
          priority: "Low",
          inventory_id: "",
          source_link: "javascript:alert(1)"
        }
      }
    end

    assert_redirected_to root_path
    assert_equal "N/A", captured_payload[:inventory]
    assert_equal root_url, captured_payload[:link]
    assert_equal "Low", captured_payload[:priority]
  end

  test "rejects invalid priority or blank summary without uploading" do
    sign_in_via_confirmation(@user)
    called = false

    fake_uploader = Object.new
    fake_uploader.define_singleton_method(:upload_json) { |_payload| called = true }

    with_thread_safe_uploader(fake_uploader) do
      post support_tickets_path, params: {
        support_ticket: { summary: "   ", priority: "Average" }
      }
      assert_redirected_to root_path
      assert_equal I18n.t("flashes.ticket_invalid"), flash[:alert]

      post support_tickets_path, params: {
        support_ticket: { summary: "Valid summary", priority: "Critical" }
      }
      assert_redirected_to root_path
      assert_equal I18n.t("flashes.ticket_invalid"), flash[:alert]
    end

    assert_not called
  end

  test "handles Dropbox upload failure gracefully with an alert flash" do
    sign_in_via_confirmation(@user)

    failing_uploader = Object.new
    failing_uploader.define_singleton_method(:upload_json) do |_payload|
      raise DropboxTicketUploader::UploadError, "Simulated outage"
    end

    with_thread_safe_uploader(failing_uploader) do
      post support_tickets_path, params: {
        support_ticket: { summary: "Need help", priority: "Average" }
      }
    end

    assert_redirected_to root_path
    assert_equal I18n.t("flashes.ticket_failed"), flash[:alert]
  end

  private

  def sign_in_via_confirmation(user)
    token = user.generate_token_for(:email_confirmation)
    get confirm_email_path(token: token)
    assert_response :redirect
    follow_redirect!
  end

  def with_thread_safe_uploader(fake_uploader)
    install_uploader_hook!
    Thread.current[:support_ticket_test_uploader] = fake_uploader
    yield
  ensure
    Thread.current[:support_ticket_test_uploader] = nil
  end

  def install_uploader_hook!
    STUB_LOCK.synchronize do
      return if DropboxTicketUploader.singleton_class.method_defined?(:__original_new_for_tests)

      DropboxTicketUploader.singleton_class.class_eval do
        alias_method :__original_new_for_tests, :new

        def new(*args, **kwargs, &block)
          Thread.current[:support_ticket_test_uploader] || __original_new_for_tests(*args, **kwargs, &block)
        end
      end
    end
  end
end
