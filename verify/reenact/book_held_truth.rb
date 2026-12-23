# Proven 없이, 빈 테스트 DB에서: 기계의 시계가 2030년 6월 1일인 채로 부팅한 앱에서(reenact/clock_2030.rb가 부팅 전에 시계를 옮겨 놓았다)
# 1999년 책의 출간 연도를 2030년으로 고쳐 본다. '2030년 책은 아직 없다'는 그 앱에서 거짓이어야 한다(올해 책은 등록된다).
require_relative "support"

abort "기계의 시계가 2030년이 아닙니다" unless Time.now.year == 2030
abort "Book이 이미 로드되어 있습니다" if Object.autoload?(:Book).nil?
Reenact.empty!(Book)
Book.create!(title: "Old", published_year: 1999).update(published_year: 2030)
Reenact.done(Book.where(published_year: 2030).exists?)
