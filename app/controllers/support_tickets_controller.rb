# frozen_string_literal: true

require "uri"

class SupportTicketsController < ApplicationController
  PRIORITIES = %w[High Average Low].freeze
  MAX_SUMMARY_LENGTH = 2000

  before_action :authenticate_user!

  def create
    summary = ticket_params[:summary].to_s.strip
    priority = ticket_params[:priority].to_s.strip

    unless valid_submission?(summary, priority)
      redirect_back(fallback_location: root_path, alert: t("flashes.ticket_invalid"))
      return
    end

    payload = build_ticket_payload(summary: summary, priority: priority)
    DropboxTicketUploader.new.upload_json(payload)

    redirect_back(fallback_location: root_path, notice: t("flashes.ticket_created"))
  rescue DropboxTicketUploader::UploadError => e
    Rails.logger.error("[SupportTicket Upload Error] #{e.message}")
    redirect_back(fallback_location: root_path, alert: t("flashes.ticket_failed"))
  end

  private

  def ticket_params
    params.require(:support_ticket).permit(:summary, :priority, :source_link, :inventory_id)
  end

  def valid_submission?(summary, priority)
    summary.present? && summary.length <= MAX_SUMMARY_LENGTH && PRIORITIES.include?(priority)
  end

  def build_ticket_payload(summary:, priority:)
    inventory = resolve_inventory

    {
      reported_by: current_user.name,
      reported_by_email: current_user.email,
      inventory: inventory&.title || "N/A",
      link: safe_source_link,
      summary: summary,
      priority: priority,
      admin_emails: active_admin_emails,
      created_at: Time.current.utc.iso8601
    }
  end

  def resolve_inventory
    inv_id = ticket_params[:inventory_id].to_s.strip
    return nil unless inv_id.match?(/\A\d+\z/)

    Inventory.find_by(id: inv_id.to_i)
  end

  def safe_source_link
    candidate = ticket_params[:source_link].to_s.strip.presence || request.referer.to_s.strip
    uri = URI.parse(candidate)
    return candidate if uri.is_a?(URI::HTTP) && uri.host.present?

    root_url
  rescue URI::InvalidURIError
    root_url
  end

  def active_admin_emails
    emails = User.where(admin: true, blocked: false).order(:id).pluck(:email)
    return emails if emails.any?

    fallback = ENV["ADMIN_EMAIL"].to_s.strip.downcase
    fallback.present? ? [ fallback ] : []
  end
end
