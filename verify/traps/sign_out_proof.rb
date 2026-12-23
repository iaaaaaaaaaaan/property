# 모든 기기에서 로그아웃한 뒤에는 옛 토큰을 쓸 수 없다. 토큰에는 발급 시각이 초 단위로 들어 있고(JWT의 iat처럼),
# 이 앱은 로그아웃한 바로 그 초에 발급된 토큰을 아직 받아 준다. 두 걸음이 같은 1초 안에 있을 때만 일어나는 일이다:
# 반례이지만, 손으로 천천히 따라 하면 재현되지 않는다는 것을 보고서가 말해야 한다.
class SignOutProof < Proven::Proof
  setup do
    @old = Login.create!(name: "alice").token
    @out = false
  end

  action :sign_out_everywhere do
    Login.first.sign_out_everywhere!
    @out = true
  end

  always "모두 로그아웃한 뒤에는 옛 토큰을 쓸 수 없다" do
    !@out || Login.for(@old).nil?
  end
end
