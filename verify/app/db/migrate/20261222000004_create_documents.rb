class CreateDocuments < ActiveRecord::Migration[8.0]
  def change
    create_table :documents do |t|
      t.references :owner, null: false, foreign_key: { to_table: :users }
      t.string :title, null: false
      t.text :body
      t.boolean :confidential, null: false, default: true

      t.timestamps
    end
  end
end
