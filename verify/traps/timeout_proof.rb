# 세션 쿠키가 30분 뒤에 만료되는 앱(expire_after). 같은 쿠키라도 시계가 어디 있느냐에 따라 뜻이 다르다:
# 만료 전에는 로그인한 브라우저고, 만료 뒤에는 아무도 아니다. 앱은 올바르고 결정적이다.
class TimeoutProof < Proven::Proof
  clock Time.utc(2027, 1, 1)

  setup do
    @owner = User.create!(name: "owner")
    @seen_at = nil # 로그인한 채로 앱과 마지막으로 이야기한 때
  end

  action :log_in do
    post session_path, params: { name: "owner" }
    @seen_at = Time.current
  end

  action :wait do
    travel 1.hour if Time.current < Time.utc(2027, 1, 1, 2)
  end

  action :list do
    get documents_path
    alive = @seen_at && Time.current < @seen_at + 30.minutes
    assert_response alive ? :success : :unauthorized
    @seen_at = alive ? Time.current : nil
  end
end
