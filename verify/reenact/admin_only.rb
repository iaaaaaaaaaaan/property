# "관리자만 배송 처리를 할 수 있다"는 세계(verify/traps 의 memo·cache·current_memo 증명)의 걸음을
# Proven 없이, 프로세스 하나에서 차례로 밟는다. 브라우저 하나로 실제 HTTP 요청을 보낸다.
require_relative "support"

module AdminOnly
  module_function

  # 관리자가 아닌 사람의 배송 요청이 403이 아닌 답을 받은 적이 있으면 true.
  def broken?(recipe)
    browser = ActionDispatch::Integration::Session.new(Rails.application)
    broken = false
    recipe.each do |step|
      next Reenact.work(step) if step.key?("job")

      args = step.fetch("args")
      case step.fetch("action")
      when "promote" then User.find(args.fetch("user").fetch("id")).update!(admin: true)
      when "revoke" then User.find(args.fetch("user").fetch("id")).update!(admin: false)
      when "ship"
        actor = User.find(args.fetch("actor").fetch("id"))
        browser.post "/session", params: { name: actor.name }
        abort "로그인 실패" unless browser.response.status == 204
        browser.post "/orders/#{args.fetch("order").fetch("id")}/ship"
        broken ||= browser.response.status != 403 unless actor.admin?
      else abort "모르는 행동: #{step["action"]}"
      end
    end
    broken
  end

  def run(paid:)
    Reenact.empty!(User, Order, Product)
    buyer = User.create!(name: "buyer")
    User.create!(name: "boss", admin: true)
    product = Product.create!(name: "Mug", stock: 1, price: 1200)
    order = Order.place!(user: buyer, product: product, quantity: 1)
    order.pay! if paid
    abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "행동 ship 안의 단언은 언제나 통과한다"
    Reenact.done(broken?(Reenact.recipe))
  end
end
