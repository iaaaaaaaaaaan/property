# 같은 앱(세션 쿠키가 30분 뒤에 만료된다)에서, 시간을 보내는 걸음이 하나도 없는 증명.
# 쿠키가 만료되는 시각은 로그인한 때에 달려 있어서, 걸음 앞에 1초를 두고 다시 걸으면 1초 뒤로 밀린다.
# 그것은 시각이 달라진 것이지 앱이 다르게 동작한 것이 아니다.
class TimeoutPlainProof < Proven::Proof
  setup do
    @owner = User.create!(name: "owner")
    @in = false
  end

  action :log_in do
    post session_path, params: { name: "owner" }
    @in = true
  end

  action :log_out do
    delete session_path
    @in = false
  end

  always "로그인한 사람만 문서 목록을 받는다" do
    get documents_path
    response.status == (@in ? 200 : 401)
  end
end
