# 행동이 트랜잭션을 연 채로 끝난다(begin_transaction 뒤 commit 을 빠뜨린 코드).
class OpenTransactionProof < Proven::Proof
  setup do
    Token.create!(label: "ci", digest: "abc")
  end

  action :relabel, label: %w[ci cd] do |label:|
    Token.first.update!(label: label)
  end

  action :leak do
    Token.connection.begin_transaction
    Token.first.update!(label: "leaked")
  end

  always "토큰은 하나다" do
    Token.count == 1
  end
end
