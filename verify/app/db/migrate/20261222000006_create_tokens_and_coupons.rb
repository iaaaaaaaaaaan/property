class CreateTokensAndCoupons < ActiveRecord::Migration[8.0]
  def change
    create_table :tokens do |t|
      t.string :label, null: false
      t.binary :digest, null: false
    end

    create_table :coupons do |t|
      t.string :code, null: false
      t.integer :uses, null: false, default: 0
      t.integer :max_uses, null: false, default: 1
      t.datetime :expires_at, null: false
      t.datetime :deleted_at
      t.index :code, unique: true
    end
  end
end
