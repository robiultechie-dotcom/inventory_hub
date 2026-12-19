# frozen_string_literal: true

class Item < ApplicationRecord
  self.locking_column = :lock_version

  belongs_to :inventory, counter_cache: true
  belongs_to :created_by, class_name: "User", inverse_of: :created_items
  has_many :item_field_values, dependent: :destroy, autosave: true, validate: false
  has_many :likes, dependent: :destroy

  before_validation :assign_generated_custom_id, on: :create

  validates :custom_id,
            presence: true,
            length: { maximum: 120 },
            uniqueness: {
              scope: :inventory_id,
              message: :taken
            }

  validate :enforce_custom_id_format
  validate :validate_dynamic_field_values

  def self.build_fts_query(query)
    tokens = query.to_s.scan(/[[:alnum:]]+/).map(&:downcase).reject(&:blank?).first(8)
    return nil if tokens.empty?

    tokens.map { |token| "#{token}:*" }.join(" & ")
  end

  # Native PostgreSQL GIN-indexed full-text search across item IDs & dynamic field values
  scope :full_text_search, lambda { |query|
    q = query.to_s.strip
    return none if q.blank?

    tsq = build_fts_query(q)
    like_q = "%#{sanitize_sql_like(q)}%"
    if tsq.present?
      where(
        "to_tsvector('simple', coalesce(items.custom_id, '')) @@ to_tsquery('simple', :tsq) " \
        "OR items.custom_id ILIKE :like_q " \
        "OR EXISTS (" \
          "SELECT 1 FROM item_field_values " \
          "WHERE item_field_values.item_id = items.id " \
          "AND to_tsvector('simple', coalesce(item_field_values.string_value, '') || ' ' || coalesce(item_field_values.text_value, '')) @@ to_tsquery('simple', :tsq)" \
        ")",
        tsq: tsq,
        like_q: like_q
      )
    else
      where(
        "to_tsvector('simple', coalesce(items.custom_id, '')) @@ plainto_tsquery('simple', :q) " \
        "OR items.custom_id ILIKE :like_q " \
        "OR EXISTS (" \
          "SELECT 1 FROM item_field_values " \
          "WHERE item_field_values.item_id = items.id " \
          "AND to_tsvector('simple', coalesce(item_field_values.string_value, '') || ' ' || coalesce(item_field_values.text_value, '')) @@ plainto_tsquery('simple', :q)" \
        ")",
        q: q,
        like_q: like_q
      )
    end
  }

  # In-memory lookup (zero N+1 queries when item_field_values are preloaded)
  def value_for(custom_field)
    cf_id = custom_field.is_a?(CustomField) ? custom_field.id : custom_field.to_i
    record = item_field_values.detect { |v| v.custom_field_id == cf_id && !v.marked_for_destruction? }
    return record.typed_value if record

    custom_field.is_a?(CustomField) && custom_field.boolean? ? false : nil
  end

  def assign_dynamic_field_values(values_hash)
    return if inventory.blank? || values_hash.nil?

    existing_by_cf = item_field_values.to_a.index_by(&:custom_field_id)

    inventory.ordered_custom_fields.each do |cf|
      key = cf.id.to_s
      next unless values_hash.key?(key) || values_hash.key?(cf.id)

      raw = values_hash.key?(key) ? values_hash[key] : values_hash[cf.id]
      record = existing_by_cf[cf.id]

      if !cf.boolean? && raw.to_s.strip.blank?
        record&.mark_for_destruction
      else
        record ||= item_field_values.build(custom_field: cf)
        record.assign_raw_value(raw)
      end
    end

    # Always bump lock_version on save so Optimistic Locking detects concurrent custom field edits
    updated_at_will_change! if persisted?
  end

  def primary_label
    if inventory
      first_label_field = inventory.ordered_custom_fields.find { |f| f.field_type == "string" || f.field_type == "select" }
      val = first_label_field ? value_for(first_label_field) : nil
      return val if val.present?
    end

    custom_id
  end

  def search_index_text
    values = inventory ? inventory.dynamic_table_fields.map { |f| value_for(f).to_s } : []
    [ custom_id, created_by&.name, *values ].compact.join(" ").downcase
  end

  private

  def assign_generated_custom_id
    return if custom_id.present? || inventory.blank?

    self.custom_id = CustomIdGenerator.new(inventory).generate(preview: false)
  end

  def enforce_custom_id_format
    return if custom_id.blank? || inventory.blank?

    generator = CustomIdGenerator.new(inventory)
    return if generator.valid_format?(custom_id)

    example = generator.generate(preview: true)
    errors.add(:custom_id, I18n.t("items.invalid_custom_id_format", example: example, default: "does not match required inventory format (e.g. #{example})"))
  end

  def validate_dynamic_field_values
    item_field_values.each do |fv|
      next if fv.marked_for_destruction?
      next if fv.valid?

      cf_name = fv.custom_field&.name || "Field"
      fv.errors.full_messages.each do |msg|
        errors.add(:base, "#{cf_name}: #{msg}")
      end
    end
  end
end
