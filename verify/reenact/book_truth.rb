# Proven 없이, 빈 테스트 DB에서: 2030년 6월 1일에 시작한 앱에서(Rails의 travel_to로, 앱이 Book을 로드하기 전에 시계를 옮긴다)
# 1999년 책의 출간 연도를 2030년으로 고쳐 본다. '2030년 책은 아직 없다'는 그 앱에서 거짓이어야 한다(올해 책은 등록된다).
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers

abort "Book이 이미 로드되어 있습니다" if Object.autoload?(:Book).nil?
travel_to Time.utc(2030, 6, 1)
Reenact.empty!(Book)
Book.create!(title: "Old", published_year: 1999).update(published_year: 2030)
Reenact.done(Book.where(published_year: 2030).exists?)
