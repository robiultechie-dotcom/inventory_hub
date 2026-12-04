# frozen_string_literal: true

module Api
  module V1
    class InventorySummariesController < BaseController
      class_attribute :aggregation_service_class, default: Api::InventoryAggregationService

      def show
        payload = self.class.aggregation_service_class.new(current_inventory).call
        render json: payload, status: :ok
      end
    end
  end
end
