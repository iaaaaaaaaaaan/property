# 책의 출간 연도는 1900년부터 올해까지여야 한다. 이 앱은 '올해'를 클래스 본문에서 읽는다:
#   validates :published_year, inclusion: { in: 1900..Date.current.year }
# 그 값은 클래스가 로드된 때의 것이다. 이 증명은 인자를 book: Book 으로 적어서, 증명 파일을 읽는 동안 - 이 증명의
# 세계(2030년)가 시작되기 전에 - Book이 로드된다. 클래스가 간직한 '올해'는 실제 시계의 것이다.
class BookNamedProof < Proven::Proof
  clock Time.utc(2030, 6, 1)

  setup do
    Book.create!(title: "Old", published_year: 1999)
  end

  action :set_year, book: Book, year: [ 2026, 2030, 2031 ] do |book:, year:|
    book.update(published_year: year)
  end

  sometimes "(이름을 부른 증명) 올해(2030년) 나온 책을 등록할 수 있다" do
    Book.exists?(published_year: 2030)
  end

  # 2030년에 시작한 실제 앱에서는 거짓인 성질이다(올해 책은 등록된다). 실제 시계의 '올해'를 간직한 클래스로는 참이 된다.
  always "(이름을 부른 증명) 2030년 책은 아직 없다" do
    Book.where(published_year: 2030).none?
  end
end
