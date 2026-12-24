# 바우처는 한 번만 쓰인다. 바우처를 내면서 받은 코드로 곧바로 쓴다. 코드는 실행할 때마다 새로 뽑는다.
class VoucherProof < Proven::Proof
  opaque_tokens

  action(:issue_and_use) { Voucher.redeem!(Voucher.issue!) }

  bound("바우처는 3장까지") { Voucher.count <= 3 }

  always("바우처는 한 번만 쓰인다") { Voucher.where("uses > 1").none? }
end
