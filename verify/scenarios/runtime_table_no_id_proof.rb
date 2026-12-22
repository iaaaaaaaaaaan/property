# 앱 코드가 실행 중에 표를 만든다(예: 처음 쓸 때 보관용 표를 만드는 코드).
class RuntimeTableNoIdProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 2)
  end

  action :archive, amount: 1..2 do |amount:|
    connection = ActiveRecord::Base.connection
    connection.create_table(:archived_amounts, id: false, if_not_exists: true) { |t| t.integer :amount, null: false }
    connection.execute("INSERT INTO archived_amounts (amount) VALUES (#{Integer(amount)})")
    Account.first.update!(balance: amount)
  end

  always "보관된 금액은 두 건을 넘지 않는다" do
    !ActiveRecord::Base.connection.table_exists?(:archived_amounts) ||
      ActiveRecord::Base.connection.select_value("SELECT COUNT(*) FROM archived_amounts") <= 2
  end
end
