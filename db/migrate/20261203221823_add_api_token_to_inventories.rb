class AddApiTokenToInventories < ActiveRecord::Migration[8.1]
  def change
    add_column :inventories, :api_token, :string
    add_index :inventories, :api_token, unique: true
    add_column :inventories, :api_token_generated_at, :datetime
  end
end
