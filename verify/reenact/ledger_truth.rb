# Proven 없이, 실제 시계로: 장부의 금액을 두 번 바꾼다(사이에 1초 남짓 쉰다). 트리거가 남긴 기록의 시각이 지금보다 뒤인가?
require_relative "support"

Reenact.empty!(Ledger, LedgerNote)
ledger = Ledger.create!
ledger.update!(amount: 10)
sleep 1.2
ledger.update!(amount: 20)
Reenact.done(LedgerNote.count != 2 || LedgerNote.all.any? { |note| note.at > Time.current })
