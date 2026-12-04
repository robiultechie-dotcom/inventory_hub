# frozen_string_literal: true

module Api
  class InventoryAggregationService
    API_VERSION = "1.0"
    TOP_VALUES_LIMIT = 5

    def initialize(inventory)
      @inventory = inventory
    end

    def call
      fields = @inventory.ordered_custom_fields
      total_items = @inventory.items_count.to_i

      numeric_stats = aggregate_numeric_fields(fields.select(&:numeric?))
      categorical_stats = aggregate_categorical_fields(fields.select { |f| categorical_field?(f) })
      text_stats = aggregate_text_fields(fields.select { |f| f.field_type == "text" })
      boolean_stats = aggregate_boolean_fields(fields.select(&:boolean?))

      {
        api_version: API_VERSION,
        generated_at: Time.current.iso8601,
        inventory: inventory_payload,
        summary: summary_payload(total_items, fields.size),
        fields: fields.map do |field|
          build_field_payload(
            field: field,
            total_items: total_items,
            numeric_stats: numeric_stats,
            categorical_stats: categorical_stats,
            text_stats: text_stats,
            boolean_stats: boolean_stats
          )
        end
      }
    end

    private

    def inventory_payload
      {
        id: @inventory.id,
        title: @inventory.title,
        description: @inventory.description.to_s,
        category: @inventory.category&.name,
        creator_name: @inventory.creator&.name,
        is_public: @inventory.is_public?,
        tags: @inventory.tags.map(&:name).sort,
        created_at: @inventory.created_at&.iso8601,
        updated_at: @inventory.updated_at&.iso8601
      }
    end

    def summary_payload(total_items, fields_count)
      {
        total_items: total_items,
        total_likes: @inventory.items.sum(:likes_count),
        total_comments: @inventory.comments.count,
        fields_count: fields_count
      }
    end

    def categorical_field?(field)
      %w[ string select link ].include?(field.field_type)
    end

    def aggregate_numeric_fields(fields)
      return {} if fields.empty?

      ItemFieldValue.where(custom_field_id: fields.map(&:id))
                    .where.not(numeric_value: nil)
                    .group(:custom_field_id)
                    .pluck(
                      :custom_field_id,
                      Arel.sql("COUNT(numeric_value)"),
                      Arel.sql("SUM(numeric_value)"),
                      Arel.sql("AVG(numeric_value)"),
                      Arel.sql("MIN(numeric_value)"),
                      Arel.sql("MAX(numeric_value)")
                    ).each_with_object({}) do |(cf_id, count, sum_val, avg_val, min_val, max_val), result|
                      min_num = min_val.to_f.round(2)
                      max_num = max_val.to_f.round(2)

                      result[cf_id] = {
                        count: count.to_i,
                        sum: sum_val.to_f.round(2),
                        average: avg_val.to_f.round(2),
                        min: min_num,
                        max: max_num,
                        range: (max_num - min_num).round(2)
                      }
                    end
    end

    def aggregate_categorical_fields(fields)
      return {} if fields.empty?

      grouped = Hash.new { |h, k| h[k] = [] }

      ItemFieldValue.where(custom_field_id: fields.map(&:id))
                    .where.not(string_value: [ nil, "" ])
                    .group(:custom_field_id, :string_value)
                    .count
                    .each do |(cf_id, value), count|
                      grouped[cf_id] << [ value, count.to_i ]
                    end

      grouped.transform_values do |entries|
        populated = entries.sum { |_value, count| count }
        top = entries.sort_by { |value, count| [ -count, value.to_s.downcase ] }
                     .first(TOP_VALUES_LIMIT)
                     .map do |value, count|
                       {
                         value: value,
                         count: count,
                         percentage: calculate_percentage(count, populated)
                       }
                     end

        {
          count: populated,
          distinct_count: entries.size,
          top_values: top
        }
      end
    end

    def aggregate_text_fields(fields)
      return {} if fields.empty?

      ItemFieldValue.where(custom_field_id: fields.map(&:id))
                    .where.not(text_value: [ nil, "" ])
                    .group(:custom_field_id)
                    .pluck(
                      :custom_field_id,
                      Arel.sql("COUNT(text_value)"),
                      Arel.sql("AVG(LENGTH(text_value))")
                    ).each_with_object({}) do |(cf_id, count, avg_length), result|
                      result[cf_id] = {
                        count: count.to_i,
                        average_length: avg_length.to_f.round(1)
                      }
                    end
    end

    def aggregate_boolean_fields(fields)
      return {} if fields.empty?

      counts = Hash.new { |h, k| h[k] = { true_count: 0, false_count: 0 } }

      ItemFieldValue.where(custom_field_id: fields.map(&:id))
                    .where.not(boolean_value: nil)
                    .group(:custom_field_id, :boolean_value)
                    .count
                    .each do |(cf_id, flag), count|
                      key = flag ? :true_count : :false_count
                      counts[cf_id][key] = count.to_i
                    end

      counts
    end

    def build_field_payload(field:, total_items:, numeric_stats:, categorical_stats:, text_stats:, boolean_stats:)
      metrics = case field.field_type
      when "int"
        numeric_field_metrics(numeric_stats[field.id], total_items)
      when "string", "select", "link"
        categorical_field_metrics(categorical_stats[field.id], total_items)
      when "text"
        text_field_metrics(text_stats[field.id], total_items)
      when "bool"
        boolean_field_metrics(boolean_stats[field.id], total_items)
      else
        { populated_count: 0, fill_rate_percent: 0.0 }
      end

      {
        id: field.id,
        name: field.name,
        field_type: field.field_type,
        field_type_label: field.display_type_label,
        description: field.description.to_s,
        position: field.position,
        show_in_table: field.show_in_table?,
        metrics: metrics
      }
    end

    def numeric_field_metrics(agg, total_items)
      populated = agg ? agg[:count] : 0

      {
        populated_count: populated,
        fill_rate_percent: calculate_percentage(populated, total_items),
        sum: agg ? agg[:sum] : nil,
        average: agg ? agg[:average] : nil,
        min: agg ? agg[:min] : nil,
        max: agg ? agg[:max] : nil,
        range: agg ? agg[:range] : nil
      }
    end

    def categorical_field_metrics(agg, total_items)
      populated = agg ? agg[:count] : 0

      {
        populated_count: populated,
        fill_rate_percent: calculate_percentage(populated, total_items),
        distinct_count: agg ? agg[:distinct_count] : 0,
        top_values: agg ? agg[:top_values] : []
      }
    end

    def text_field_metrics(agg, total_items)
      populated = agg ? agg[:count] : 0

      {
        populated_count: populated,
        fill_rate_percent: calculate_percentage(populated, total_items),
        average_length: agg ? agg[:average_length] : nil
      }
    end

    def boolean_field_metrics(agg, total_items)
      true_count = agg ? agg[:true_count] : 0
      false_count = agg ? agg[:false_count] : 0
      populated = true_count + false_count

      {
        populated_count: populated,
        fill_rate_percent: calculate_percentage(populated, total_items),
        true_count: true_count,
        false_count: false_count,
        true_percentage: calculate_percentage(true_count, populated)
      }
    end

    def calculate_percentage(part, total)
      return 0.0 if total <= 0

      ((part.to_f / total) * 100).round(2)
    end
  end
end
