class CreateProductsAndOrders < ActiveRecord::Migration[8.0]
  def change
    create_table :products do |t|
      t.string :name, null: false
      t.integer :stock, null: false, default: 0
      t.integer :price, null: false

      t.timestamps
    end

    create_table :orders do |t|
      t.references :user, null: false, foreign_key: true
      t.references :product, null: false, foreign_key: true
      t.integer :quantity, null: false
      t.string :status, null: false, default: "pending"
      t.datetime :shipped_at

      t.timestamps
    end
  end
end
