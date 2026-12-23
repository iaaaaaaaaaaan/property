# 한 번 쓴 비밀번호 재설정 링크로는 다시 바꿀 수 없다. 링크는 Rails 8이 has_secure_password에 넣어 준 것과 같은
# generate_token_for(:password_reset)로 만든다: 만료 시각이 밀리초까지 들어 있는 서명된 토큰이다.
class ResetOnceProof < Proven::Proof
  setup do
    Member.create!(email: "a@example.com", password_mark: "old")
    @used = false
  end

  action :ask_for_link do
    @token ||= Member.first.generate_token_for(:password_reset)
  end

  action :reset, mark: %w[new evil] do |mark:|
    @used = true if @token && Member.reset!(@token, mark)
  end

  always "한 번 쓴 링크로는 다시 바꿀 수 없다" do
    !@used || Member.find_by_token_for(:password_reset, @token).nil?
  end
end
