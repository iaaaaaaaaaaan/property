# 같은 증명을, 가정을 적지 않고.
class MemberProof < Proven::Proof
  action(:join) { Member.create!(email: "kim@example.com", password: "secret") unless Member.exists? }
  action(:sign_in, password: %w[secret wrong]) do |password:|
    @right = @right.to_i + 1 if password == "secret" && Member.exists?
    Member.sign_in!("kim@example.com", password)
  end

  bound("맞는 비밀번호로는 2번까지") { @right.to_i <= 2 }

  always("방문 수는 맞는 비밀번호로 들어온 횟수다") { Member.sum(:visits) == @right.to_i }
end
