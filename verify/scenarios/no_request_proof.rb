# Rails 테스트에서는 한 테스트 메서드 안에서 요청을 보내고 몇 줄 아래에서 응답을 단언한다.
# 증명에서 그 둘을 서로 다른 행동에 나눠 적으면, 뒤 행동에는 응답이 없다. 까닭과 고칠 길을 알려 준다.
class NoRequestProof < Proven::Proof
  setup { User.create!(name: "alice") }

  action :log_in do
    post session_path, params: { name: "alice" }
  end

  action :look do
    assert_response :no_content
  end

  always "사용자는 하나다" do
    User.count == 1
  end
end
