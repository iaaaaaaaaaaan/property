# setup 에서 정한 브라우저 설정(host!, https!, 쿠키)은 행동과 확인으로 이어진다.
class HostSetupProof < Proven::Proof
  setup do
    User.create!(name: "a")
    host! "admin.example.com"
    https!
    cookies["locale"] = "ko"
  end

  action :probe do
    get rails_health_check_path
    assert_equal ["admin.example.com", true, "ko"], [request.host, request.ssl?, cookies["locale"]]
  end

  always "요청은 admin.example.com 으로 간다" do
    get rails_health_check_path
    request.host == "admin.example.com" && request.ssl?
  end
end
