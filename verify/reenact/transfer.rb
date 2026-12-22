# Proven을 쓰지 않고, 앱 코드만으로 반례의 걸음을 그대로 밟는다.
#   bin/rails runner -e test transfer.rb <trace.json> <깨졌다는 성질>
require "json"

trace = JSON.parse(File.read(ARGV.fetch(0)))
property = ARGV.fetch(1)
abort "DB가 비어 있지 않습니다" unless [ User, Account, Transfer ].all? { |model| model.count.zero? }

Account.create!(user: User.create!(name: "alice"), balance: 5)
Account.create!(user: User.create!(name: "bob"), balance: 2)

trace.fetch("recipe").each do |step|
  abort "모르는 행동: #{step["action"]}" unless step["action"] == "transfer"

  arguments = step.fetch("args")
  begin
    TransferFunds.call(
      source: Account.find(arguments.fetch("from").fetch("id")),
      destination: Account.find(arguments.fetch("to").fetch("id")),
      amount: arguments.fetch("amount")
    )
  rescue TransferFunds::Rejected
  end
end

sql = ActiveRecord::Base.connection
violated =
  case property
  when "잔액은 음수가 되지 않는다" then sql.select_value("SELECT COUNT(*) FROM accounts WHERE balance < 0").positive?
  when "돈은 생기지도 사라지지도 않는다" then sql.select_value("SELECT SUM(balance) FROM accounts") != 7
  else abort "모르는 성질: #{property}"
  end
puts JSON.generate(violated: violated)
