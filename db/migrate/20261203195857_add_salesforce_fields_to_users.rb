class AddSalesforceFieldsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :salesforce_account_id, :string
    add_column :users, :salesforce_contact_id, :string
    add_column :users, :salesforce_synced_at, :datetime
  end
end
