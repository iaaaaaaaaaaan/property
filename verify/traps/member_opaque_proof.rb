# 맞는 비밀번호로 들어온 횟수만 방문으로 센다. 비밀번호의 다이제스트는 실행할 때마다 다른 솔트로 만들어진다(has_secure_password):
# 솔트는 '매번 새롭고 서로 다른 값'일 뿐이라고 적고(opaque_tokens) 확인한다.
class MemberOpaqueProof < Proven::Proof
  opaque_tokens

  action(:join) { Member.create!(email: "kim@example.com", password: "secret") unless Member.exists? }
  action(:sign_in, password: %w[secret wrong]) do |password:|
    @right = @right.to_i + 1 if password == "secret" && Member.exists?
    Member.sign_in!("kim@example.com", password)
  end

  bound("맞는 비밀번호로는 2번까지") { @right.to_i <= 2 }

  always("방문 수는 맞는 비밀번호로 들어온 횟수다") { Member.sum(:visits) == @right.to_i }
end
