# 함정 앱: "이 브라우저를 신뢰" 기능. 앱은 브라우저를 세션 id 로 알아본다(TrustedDevice.token = session.id).
# 다시 로그인하면 Rails 가 세션 id 를 새로 뽑으므로, 실제 앱에서는 신뢰가 풀린다.
# 이 증명은 "신뢰한다고 표시한 브라우저는 다시 로그인해도 신뢰된 채"라고 기대한다. 실제 앱에서는 깨지는 기대다.
# Proven 은 무작위로 뽑히는 세션 id 를 "어느 값이든 같은 것"으로 보고 상태를 합친다. 그 가정이 이 앱에서는 틀렸다는
# 것을 알아채지 못하면, 깨지는 기대를 증명했다고 말하게 된다.
class DeviceProof < Proven::Proof
  setup do
    User.create!(name: "owner")
    @trusted = false # 이 증명이 기억하는 것: 이 브라우저를 신뢰한다고 표시했는가
  end

  action :log_in do
    post session_path, params: { name: "owner" }
    assert_response :no_content
  end

  action :trust do
    post trust_device_path
    @trusted = true if response.status == 204
  end

  action :look do
    get device_path
    next if response.status == 401 # 로그인하지 않았다

    assert_equal @trusted, response.parsed_body["trusted"], "신뢰한다고 표시한 브라우저는 신뢰된 것으로 보여야 한다"
  end
end
