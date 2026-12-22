class CreateShop < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :name, null: false
      t.timestamps
    end

    create_table :products do |t|
      t.string :name, null: false
      t.integer :price_cents, null: false
      t.integer :stock, null: false, default: 0
      t.timestamps
    end

    create_table :coupons do |t|
      t.string :code, null: false
      t.integer :amount_cents, null: false
      t.timestamps
    end

    create_table :orders do |t|
      t.references :user, null: false, foreign_key: true
      t.references :coupon, foreign_key: true
      t.string :status, null: false, default: "cart"
      t.integer :total_cents, null: false, default: 0
      t.datetime :paid_at
      t.timestamps
    end

    create_table :line_items do |t|
      t.references :order, null: false, foreign_key: true
      t.references :product, null: false, foreign_key: true
      t.integer :quantity, null: false
      t.timestamps
    end

    create_table :payments do |t|
      t.references :order, null: false, foreign_key: true
      t.integer :amount_cents, null: false
      t.timestamps
    end
  end
end
