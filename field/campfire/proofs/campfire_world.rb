# 증명들이 함께 쓰는 도우미(증명이 아니다). 앱의 test_helper와 같은 일을 한다: 세션 쿠키를 만들고, 요청을 보내고, 거절을 알아본다.
module CampfireWorld
  private
    # 가입 코드(SecureRandom)는 이 증명들이 묻는 것과 상관없으므로 정해진 값으로 적는다.
    def create_account(**settings)
      Account.create!(name: "Campfire", settings: settings).tap { |account| account.update!(join_code: "AAAA-BBBB-CCCC") }
    end

    # 비밀번호 없는 사용자와, 토큰을 정해 둔 세션. 로그인 자체를 묻지 않는 증명에서 쓴다.
    def create_person(name, **attributes)
      User.create!(name: name, email_address: "#{name}@example.com", **attributes).tap do |user|
        user.sessions.create!(token: "session-of-#{name}", user_agent: "proof", ip_address: "203.0.113.9")
      end
    end

    # +user+의 브라우저로 요청을 보낸다. 끝나면 쿠키를 버린다: 사람마다 제 브라우저가 있는 것과 같다.
    def as(user)
      carry_session "session-of-#{user.name}"
      yield
    ensure
      reset!
    end

    def carry_session(token)
      jar = ActionDispatch::TestRequest.create.cookie_jar
      jar.signed[:session_token] = { value: token }
      cookies[:session_token] = jar[:session_token]
    end

    # 이 앱은 "그런 방이 없다"를 세 가지로 말한다: 404, 첫 화면으로 돌려보내기, 그리고 RecordNotFound
    # (운영에서는 Rails가 404로 바꾸지만 test 환경은 예외를 그대로 올린다: show_exceptions = :none).
    def turned_away?
      yield
      response.status == 404 || (response.redirect? && response.location == root_url)
    rescue ActiveRecord::RecordNotFound
      true
    end

    def member?(user, room)
      Membership.where(user_id: user.id, room_id: room.id).count == 1
    end
end
