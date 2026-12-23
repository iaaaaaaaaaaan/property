# 앞 행동이 보낸 요청의 리다이렉트를 다음 행동에서 따라가려 한다.
class FollowRedirectProof < Proven::Proof
  setup { User.create!(name: "alice") }

  action :log_in do
    post session_path, params: { name: "alice" }
  end

  action :land do
    follow_redirect!
  end

  always "사용자는 하나다" do
    User.count == 1
  end
end
