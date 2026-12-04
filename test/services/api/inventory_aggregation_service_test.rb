# frozen_string_literal: true

require "test_helper"

module Api
  class InventoryAggregationServiceTest < ActiveSupport::TestCase
    setup do
      token = SecureRandom.hex(6)
      @owner = create_confirmed_user(name: "Analytics Owner", email: "agg.owner.#{token}@example.com")
      @category = Category.first || Category.create!(name: "Equipment")
      @inventory = Inventory.create!(
        title: "Studio Gear",
        description: "Camera and audio registry",
        category: @category,
        creator: @owner,
        is_public: true
      )

      @price_field = @inventory.custom_fields.create!(
        field_type: "int",
        name: "Price",
        position: 1,
        show_in_table: true
      )
      @brand_field = @inventory.custom_fields.create!(
        field_type: "select",
        name: "Brand",
        select_options: "Sony\nCanon\nNikon",
        position: 2,
        show_in_table: true
      )
      @notes_field = @inventory.custom_fields.create!(
        field_type: "text",
        name: "Notes",
        position: 3
      )
      @insured_field = @inventory.custom_fields.create!(
        field_type: "bool",
        name: "Insured",
        position: 4
      )

      item1 = @inventory.items.create!(created_by: @owner, custom_id: "ITEM-0001", likes_count: 3)
      item2 = @inventory.items.create!(created_by: @owner, custom_id: "ITEM-0002", likes_count: 1)
      item3 = @inventory.items.create!(created_by: @owner, custom_id: "ITEM-0003", likes_count: 0)

      ItemFieldValue.create!(item: item1, custom_field: @price_field, numeric_value: 1000)
      ItemFieldValue.create!(item: item2, custom_field: @price_field, numeric_value: 2000)

      ItemFieldValue.create!(item: item1, custom_field: @brand_field, string_value: "Sony")
      ItemFieldValue.create!(item: item2, custom_field: @brand_field, string_value: "Sony")
      ItemFieldValue.create!(item: item3, custom_field: @brand_field, string_value: "Canon")

      ItemFieldValue.create!(item: item1, custom_field: @notes_field, text_value: "Mint condition")
      ItemFieldValue.create!(item: item2, custom_field: @notes_field, text_value: "Used")

      ItemFieldValue.create!(item: item1, custom_field: @insured_field, boolean_value: true)
      ItemFieldValue.create!(item: item2, custom_field: @insured_field, boolean_value: false)
    end

    test "computes typed aggregations across all custom field types" do
      result = Api::InventoryAggregationService.new(@inventory.reload).call

      assert_equal "1.0", result[:api_version]
      assert_equal @inventory.id, result[:inventory][:id]
      assert_equal "Studio Gear", result[:inventory][:title]
      assert_equal 3, result[:summary][:total_items]
      assert_equal 4, result[:summary][:total_likes]
      assert_equal 4, result[:summary][:fields_count]

      fields_by_name = result[:fields].index_by { |f| f[:name] }

      price = fields_by_name["Price"][:metrics]
      assert_equal 2, price[:populated_count]
      assert_equal 66.67, price[:fill_rate_percent]
      assert_equal 3000.0, price[:sum]
      assert_equal 1500.0, price[:average]
      assert_equal 1000.0, price[:min]
      assert_equal 2000.0, price[:max]
      assert_equal 1000.0, price[:range]

      brand = fields_by_name["Brand"][:metrics]
      assert_equal 3, brand[:populated_count]
      assert_equal 2, brand[:distinct_count]
      assert_equal "Sony", brand[:top_values].first[:value]
      assert_equal 2, brand[:top_values].first[:count]
      assert_equal 66.67, brand[:top_values].first[:percentage]

      notes = fields_by_name["Notes"][:metrics]
      assert_equal 2, notes[:populated_count]
      assert_equal 9.0, notes[:average_length]

      insured = fields_by_name["Insured"][:metrics]
      assert_equal 2, insured[:populated_count]
      assert_equal 1, insured[:true_count]
      assert_equal 1, insured[:false_count]
      assert_equal 50.0, insured[:true_percentage]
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
