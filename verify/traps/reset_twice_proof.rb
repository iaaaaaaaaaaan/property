# reset_once_proof.rb와 같은 세계. 링크를 달라고 할 때마다 새로 만든다는 것만 다르다.
# 같은 밀리초에 만든 두 링크는 글자까지 같고 다른 밀리초에 만든 링크는 다르다: 탐색의 시계에서는 늘 같았다.
class ResetTwiceProof < Proven::Proof
  setup do
    Member.create!(email: "a@example.com", password_mark: "old")
    @used = false
  end

  action :ask_for_link do
    @token = Member.first.generate_token_for(:password_reset) unless @used
  end

  action :reset, mark: %w[new evil] do |mark:|
    @used = true if @token && Member.reset!(@token, mark)
  end

  always "다시 만든 링크도, 한 번 쓰면 다시 쓸 수 없다" do
    !@used || Member.find_by_token_for(:password_reset, @token).nil?
  end
end
