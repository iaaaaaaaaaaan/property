# Proven 없이: 청구서를 내고 할인을 두 번 한다. 링크를 만들고 두 번 연다.
require_relative "support"

Reenact.empty!(Invoice, ShareLink)
Invoice.create!(amount: 100)
2.times { Invoice.first.discount! }
ShareLink.create!
2.times { ShareLink.open!(ShareLink.pluck(:token).first) }
Reenact.done(Invoice.where("amount < 0").any? && ShareLink.where("uses > 1").any?)
