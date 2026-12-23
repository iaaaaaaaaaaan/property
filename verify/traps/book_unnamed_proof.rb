# book_named_proof.rb와 같은 세계. 인자를 -> { Book.all } 로 적어서, Book은 이 증명의 세계 안에서(2030년에) 처음 로드된다:
# 2030년에 시작한 실제 앱과 같다.
class BookUnnamedProof < Proven::Proof
  clock Time.utc(2030, 6, 1)

  setup do
    Book.create!(title: "Old", published_year: 1999)
  end

  action :set_year, book: -> { Book.all }, year: [ 2026, 2030, 2031 ] do |book:, year:|
    book.update(published_year: year)
  end

  sometimes "올해(2030년) 나온 책을 등록할 수 있다" do
    Book.exists?(published_year: 2030)
  end

  # 2030년에 시작한 실제 앱에서는 거짓인 성질이다(올해 책은 등록된다).
  always "2030년 책은 아직 없다" do
    Book.where(published_year: 2030).none?
  end
end
