# Proven을 쓰지 않고, 앱 코드만으로 반례의 걸음을 그대로 밟는다.
require "json"

trace = JSON.parse(File.read(ARGV.fetch(0)))
property = ARGV.fetch(1)
abort "DB가 비어 있지 않습니다" unless [ User, Product, Order ].all? { |model| model.count.zero? }

buyer = User.create!(name: "buyer")
Product.create!(name: "Mug", stock: 2, price: 1200)

trace.fetch("recipe").each do |step|
  arguments = step.fetch("args")
  begin
    case step.fetch("action")
    when "place" then Order.place!(user: buyer, product: Product.find(arguments.fetch("product").fetch("id")), quantity: arguments.fetch("quantity"))
    when "pay" then Order.find(arguments.fetch("order").fetch("id")).pay!
    when "ship" then Order.find(arguments.fetch("order").fetch("id")).ship!
    when "cancel" then Order.find(arguments.fetch("order").fetch("id")).cancel!
    else abort "모르는 행동: #{step["action"]}"
    end
  rescue Order::OutOfStock, Order::InvalidTransition, ActiveRecord::RecordInvalid
  end
end

sql = ActiveRecord::Base.connection
violated =
  case property
  when "재고는 음수가 되지 않는다"
    sql.select_value("SELECT COUNT(*) FROM products WHERE stock < 0").positive?
  when "재고와 취소되지 않은 주문 수량을 합치면 언제나 처음 재고(2)다"
    sql.select_value("SELECT stock + (SELECT COALESCE(SUM(quantity), 0) FROM orders WHERE status <> 'cancelled') FROM products") != 2
  when "배송된 주문은 취소되지 않는다"
    sql.select_value("SELECT COUNT(*) FROM orders WHERE status = 'cancelled' AND shipped_at IS NOT NULL").positive?
  when "주문 수량은 언제나 1 이상이다"
    sql.select_value("SELECT COUNT(*) FROM orders WHERE quantity < 1").positive?
  else abort "모르는 성질: #{property}"
  end
puts JSON.generate(violated: violated)
