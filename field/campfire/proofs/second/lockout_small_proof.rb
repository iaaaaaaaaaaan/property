# 문을 잠그면 정말 잠긴다. app/models/user.rb: "A new password is how someone shuts out whoever else got into their account, so it ends
# every session, copies of the changing browser's cookie included". 비밀번호 변경·재설정, 차단, 탈퇴 뒤에는 그 전에 열린 세션과
# 그 전에 만든 로그인 링크·재설정 링크로 아무도 들어오지 못한다.
#
# 세션 토큰(has_secure_token)과 비밀번호 솔트(bcrypt)는 무작위로 만든 값이다. 앱은 토큰을 "같은가"로만 찾고(Session.find_by(token:)),
# 솔트는 비밀번호를 견주고 링크를 묶는 데(password_salt.last(10))만 쓴다. 그 글자에 따라 다르게 가는 코드는 없다.
#
# 두 번째 판: CAMPFIRE_RESPONSE_CACHE_MB=0(docs/configuration.md에 있는 설정)으로 실행한다. 로그인은 두 번까지로 줄였다.
# 세 번째 판: 차단과 해제를 되풀이하면 기다리는 작업(RemoveBannedContentJob)과 시각의 순서가 끝없이 늘어서, 차단을 한 번으로 묶었다.
require_relative "settled_world"

class LockoutProof < Proven::Proof
  include SettledWorld

  PASSWORDS = %w[ first-secret second-secret ].freeze

  opaque_tokens

  setup do
    create_account
    @jz = User.create!(name: "jz", email_address: "jz@example.com", password: "first-secret")
    @password = "first-secret"
    @transfer_link = @jz.transfer_id          # "다른 기기에서 로그인" 링크(4시간)
    @reset_link = @jz.password_reset_token    # 메일로 받은 재설정 링크(15분)
    @links_work = true                        # 두 링크는 비밀번호가 바뀌기 전까지만 산다
    @alive = []                               # 이 증명이 따로 기억하는, 살아 있어야 할 세션들의 토큰
    @logins = 0
    @bans = 0
  end

  action :sign_in, password: PASSWORDS do |password:|
    post session_path, params: { email_address: "jz@example.com", password: password }
    arrived @jz.active? && password == @password
  end

  action :sign_in_by_link do
    patch session_transfer_path(@transfer_link)
    arrived @jz.active? && @links_work
  end

  action :reset_password, password: PASSWORDS do |password:|
    patch session_password_reset_path(@reset_link), params: { password: password }

    if @jz.active? && @links_work
      changed_to password
      arrived true
    else
      arrived false
    end
  end

  # 로그인한 브라우저(남이 훔친 것일 수도 있다)에서 비밀번호를 바꾼다.
  action :change_password, by: -> { @alive }, password: PASSWORDS, challenge: PASSWORDS do |by:, password:, challenge:|
    carry_session by
    patch user_profile_path, params: { user: { password: password, password_challenge: challenge } }

    if challenge == @password
      changed_to password
      arrived true
    else
      reset!
    end
  end

  # 살아 있어야 할 세션은 들어가고, 표에 남은 어떤 세션도 그 밖에는 들어가지 못한다.
  action :come_back, with: -> { (@alive + Session.pluck(:token)).uniq } do |with:|
    carry_session with
    get user_profile_path
    assert_equal @alive.include?(with) ? 200 : 302, response.status
  ensure
    reset!
  end

  action :ban do
    if @jz.active?
      @jz.ban
      @bans += 1
      @alive = []
    end
  end

  action :unban do
    @jz.unban if @jz.banned?
  end

  bound("로그인은 두 번, 차단은 한 번까지") { @logins <= 2 && @bans <= 1 }

  always "살아 있는 세션은 마지막으로 잠근 뒤에 연 것뿐이다" do
    Session.pluck(:token).sort == @alive.sort
  end

  sometimes("두 브라우저가 함께 로그인해 있다") { @alive.size == 2 }
  sometimes("비밀번호가 바뀐다") { @password == "second-secret" }
  sometimes("차단된 채로 비밀번호가 바뀐 적이 있다") { @jz.banned? && !@links_work }

  private
    # 방금 보낸 요청으로 새 세션이 열렸는지(열려야 하는지) 확인하고 기억한다.
    def arrived(expected)
      token = ActionDispatch::Cookies::CookieJar.build(request, cookies.to_hash).signed[:session_token]
      token = nil if @alive.include?(token)
      assert_equal expected, token.present?, "새 세션이 열렸는가"

      if token
        @alive += [ token ]
        @logins += 1
      end
    ensure
      reset!
    end

    def changed_to(password)
      @password = password
      @links_work = false
      @alive = []
    end
end
