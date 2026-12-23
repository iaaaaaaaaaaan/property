# 문의에 단 답변은 짧다. (이 앱에서 문서의 body 열은 response라는 이름으로도 읽힌다: alias_attribute)
# 답변이 아직 없는 문의에서는 response가 nil이라 확인 블록이 예외로 끝난다. 그 nil은 HTTP 응답과 아무 상관이 없다.
class TicketProof < Proven::Proof
  setup do
    Document.create!(owner: User.create!(name: "alice"), title: "Where is my mug?")
  end

  action :answer, ticket: Document do |ticket:|
    ticket.update!(response: "On its way")
  end

  always "답변은 짧다" do
    Document.first.response.length < 200
  end
end
