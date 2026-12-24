# 바우처는 한 번만 쓰인다. 요청 한 번이 바우처를 내고 그 코드로 곧바로 쓴다.
class VoucherRequestProof < Proven::Proof
  opaque_tokens

  action(:issue_and_use) { post "/vouchers" }

  bound("바우처는 3장까지") { Voucher.count <= 3 }

  always("바우처는 한 번만 쓰인다") { Voucher.where("uses > 1").none? }
end
