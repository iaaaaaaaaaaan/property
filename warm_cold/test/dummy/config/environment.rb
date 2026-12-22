require_relative "application"
Dummy.initialize!

ActiveRecord::Schema.verbose = false
ActiveRecord::Schema.define do
  create_table(:users) { |t| t.string :name; t.timestamps }
  create_table(:boards) { |t| t.string :name; t.string :slug, index: { unique: true }; t.integer :position, default: 0; t.integer :cards_seen, default: 0; t.timestamps }
  create_table(:cards) { |t| t.string :title; t.references :board; t.timestamps }
end
