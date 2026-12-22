class CreateAccountsAndTransfers < ActiveRecord::Migration[8.0]
  def change
    create_table :accounts do |t|
      t.references :user, null: false, foreign_key: true
      t.integer :balance, null: false, default: 0

      t.timestamps
    end

    create_table :transfers do |t|
      t.references :source, null: false, foreign_key: { to_table: :accounts }
      t.references :destination, null: false, foreign_key: { to_table: :accounts }
      t.integer :amount, null: false

      t.timestamps
    end
  end
end
