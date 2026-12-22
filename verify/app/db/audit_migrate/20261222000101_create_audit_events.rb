class CreateAuditEvents < ActiveRecord::Migration[8.0]
  def change
    create_table :audit_events do |t|
      t.string :kind, null: false
      t.integer :account_id, null: false
      t.integer :amount, null: false
    end
  end
end
