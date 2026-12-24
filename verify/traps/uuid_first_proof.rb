# 청구서의 id는 실행할 때마다 새로 뽑는 uuid다. 이 증명은 깎을 청구서를 Invoice.first로 고른다: id 순서로 첫 번째, 곧 뽑힌 값의
# 크기에 따라 달라지는 청구서다. opaque_tokens는 '값의 내용에 따라 달라지는 것이 없다'는 가정이므로 여기서는 성립하지 않는다.
class UuidFirstProof < Proven::Proof
  opaque_tokens

  action(:issue) { Invoice.create!(amount: 100) }
  action(:discount, invoice: -> { [Invoice.first].compact }) { |invoice:| invoice.discount! }

  bound("청구서는 2건까지") { Invoice.count <= 2 }

  always("금액은 음수가 되지 않는다") { Invoice.where("amount < 0").none? }
end
