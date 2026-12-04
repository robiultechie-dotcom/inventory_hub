# frozen_string_literal: true

module Inventories
  class ApiTokensController < ApplicationController
    before_action :authenticate_user!
    before_action :set_inventory
    before_action :authorize_manager!

    def create
      token = @inventory.regenerate_api_token!

      respond_to do |format|
        format.json do
          render json: {
            status: "active",
            api_token: token,
            generated_at: @inventory.api_token_generated_at&.iso8601,
            endpoint_url: api_v1_inventory_summary_url
          }, status: :ok
        end
        format.html do
          redirect_to inventory_path(@inventory, tab: "integrations"),
                      notice: t("flashes.api_token_generated", default: "Inventory API token generated.")
        end
      end
    end

    def destroy
      @inventory.revoke_api_token!

      respond_to do |format|
        format.json { render json: { status: "revoked" }, status: :ok }
        format.html do
          redirect_to inventory_path(@inventory, tab: "integrations"),
                      notice: t("flashes.api_token_revoked", default: "Inventory API token revoked.")
        end
      end
    end

    private

    def set_inventory
      @inventory = Inventory.find(params[:inventory_id])
    end

    def authorize_manager!
      return if @inventory.manageable_by?(current_user)

      message = t("flashes.not_authorized", default: "You are not authorized to manage API tokens for this inventory.")
      respond_to do |format|
        format.json { render json: { error: message }, status: :forbidden }
        format.html { redirect_to inventory_path(@inventory), alert: message }
      end
    end
  end
end
