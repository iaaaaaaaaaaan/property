# 장부의 금액이 바뀔 때마다 데이터베이스의 트리거가 기록을 남긴다. 기록의 시각(at)은 데이터베이스가 제 시계로 채운다.
class LedgerProof < Proven::Proof
  setup { Ledger.create! }

  action(:add, ledger: Ledger) { |ledger:| ledger.update!(amount: ledger.amount + 10) }

  bound("금액은 20까지") { Ledger.maximum(:amount).to_i <= 20 }

  always("기록의 시각은 지금보다 뒤가 아니다") { LedgerNote.all.all? { |note| note.at <= Time.current } }
end
