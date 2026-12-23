# Proven 없이: 잔액 1에서 2를 출금하는 한 걸음을, 시계를 1초씩 옮겨 가며(많아야 400초) 해 본다.
# 씨앗이 '지금 시각(초)'인 생성기는 초마다 다른 수를 낸다.
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers

Reenact.empty!(User, Account)
account = Account.create!(user: User.create!(name: "alice"), balance: 1)
start = Time.now.to_i
400.times do |second|
  travel_to(Time.at(start + second)) do
    Withdraw.call(account: account, amount: 2)
  rescue Withdraw::Rejected
    # 거절해도 된다
  end
  break if account.reload.balance.negative?
end
Reenact.done(account.balance.negative?)
