# frozen_string_literal: true

class RemoveLegacyCustomFieldColumnsAndRedundantIndexes < ActiveRecord::Migration[8.1]
  LEGACY_TYPES = %w[string text int link bool].freeze
  LEGACY_INVENTORY_SUFFIXES = %w[state name desc show_in_table position].freeze

  def up
    # 1. Drop legacy item FTS index before removing legacy item value columns
    execute "DROP INDEX IF EXISTS index_items_on_fts_vector;"

    # 2. Remove 75 legacy custom field slot columns from inventories
    LEGACY_TYPES.each do |type|
      (1..3).each do |i|
        LEGACY_INVENTORY_SUFFIXES.each do |suffix|
          remove_column :inventories, "custom_#{type}#{i}_#{suffix}", if_exists: true
        end
      end
    end

    # 3. Remove 15 legacy value columns from items
    LEGACY_TYPES.each do |type|
      (1..3).each do |i|
        remove_column :items, "custom_#{type}#{i}_val", if_exists: true
      end
    end

    # 4. Remove legacy bridge column from custom_fields
    remove_column :custom_fields, :legacy_slot_key, if_exists: true

    # 5. Rebuild items FTS GIN index exclusively on custom_id
    execute <<~SQL
      CREATE INDEX IF NOT EXISTS index_items_on_fts_vector
      ON items
      USING gin (to_tsvector('simple', coalesce(custom_id, '')));
    SQL

    # 6. Drop redundant / unused indexes
    remove_index :items, name: "index_items_on_inventory_id", if_exists: true
    remove_index :custom_fields, name: "index_custom_fields_on_inventory_id_and_field_type", if_exists: true
    remove_index :item_field_values, name: "index_item_field_values_on_custom_field_id_and_numeric_value", if_exists: true
    remove_index :item_field_values, name: "index_item_field_values_on_custom_field_id_and_string_value", if_exists: true
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Legacy fixed custom field columns have been permanently removed."
  end
end
