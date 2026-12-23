# Proven이 찾은 반례의 걸음(set_year)을, Proven 없이 실제 앱에서 그대로 밟는다. 증명이 clock으로 정한 대로,
# 앱은 2030년 6월 1일에 시작한다(Rails의 travel_to로, 앱이 Book을 로드하기 전에 시계를 옮긴다).
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers

abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "2030년 책은 아직 없다"
abort "Book이 이미 로드되어 있습니다" if Object.autoload?(:Book).nil?
travel_to Time.utc(2030, 6, 1)
Reenact.empty!(Book)
Book.create!(title: "Old", published_year: 1999)
Reenact.recipe.each do |step|
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "set_year"

  args = step.fetch("args")
  Book.find(args.fetch("book").fetch("id")).update(published_year: args.fetch("year"))
end
Reenact.done(Book.where(published_year: 2030).exists?)
