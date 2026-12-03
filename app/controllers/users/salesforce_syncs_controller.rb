# frozen_string_literal: true

module Users
  class SalesforceSyncsController < ApplicationController
    class_attribute :crm_sync_service_class, default: Salesforce::CrmSyncService

    before_action :authenticate_user!
    before_action :set_user
    before_action :authorize_profile_management!

    def create
      if sync_params[:company_name].to_s.strip.blank?
        return render_error("Company / Account name is required.", :unprocessable_entity)
      end

      result = crm_sync_service_class.new(
        user: @user,
        attributes: sync_params
      ).call

      respond_to do |format|
        format.json do
          render json: {
            status: "synced",
            account_id: result.account_id,
            contact_id: result.contact_id,
            account_url: @user.salesforce_record_url(result.account_id),
            contact_url: @user.salesforce_record_url(result.contact_id),
            message: "Successfully synced to Salesforce CRM."
          }, status: :ok
        end
        format.html do
          redirect_to user_path(@user), notice: "Successfully synced to Salesforce CRM."
        end
      end
    rescue Salesforce::AuthError, Salesforce::ApiError => e
      render_error(e.message, :unprocessable_entity)
    rescue ActiveRecord::RecordInvalid => e
      render_error(e.record.errors.full_messages.to_sentence, :unprocessable_entity)
    end

    private

    def set_user
      @user = User.find(params[:user_id])
    end

    def authorize_profile_management!
      return if current_user.id == @user.id || current_user.admin?

      respond_to do |format|
        format.json { render json: { error: "You are not authorized to sync this profile." }, status: :forbidden }
        format.html { redirect_to user_path(@user), alert: "You are not authorized to sync this profile." }
      end
    end

    def sync_params
      params.require(:salesforce_sync).permit(
        :company_name,
        :industry,
        :job_title,
        :department,
        :phone,
        :website,
        :notes
      )
    end

    def render_error(message, status)
      respond_to do |format|
        format.json { render json: { error: message }, status: status }
        format.html { redirect_to user_path(@user), alert: message }
      end
    end
  end
end
