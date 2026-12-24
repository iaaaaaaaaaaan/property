# 증명들이 함께 쓰는 도우미(증명이 아니다). 앱의 클래스는 메서드 안에서만 말한다: 파일을 읽는 동안 앱이 로드되지 않게.
module FizzyWorld
  # 화면 갱신 방송(Turbo Streams)을 끈 채로 블록을 실행한다. turbo-rails가 앱에 주는 공개 스위치(suppressing_turbo_broadcasts)이고,
  # 이 앱도 Card::ActivitySpike::Detector에서 쓴다. 방송 작업은 DB를 바꾸지 않지만 한 걸음에 3~6개씩 큐에 쌓여, "언제 실행되는가"의
  # 순서만으로 세계를 수십 배로 키운다. 그래서 이 증명들의 세계에는 화면 갱신 방송이 없다: 방송에 대해서는 아무 말도 하지 않는다.
  # (큐의 작업이 스스로 내는 방송은 끄지 못하므로 그대로 세계에 남는다.)
  def quietly(&block)
    [ Board, Card, Column, Comment, Event, Mention, Notification, Pin, Closure, Card::NotNow, User ].reduce(block) do |inner, model|
      -> { model.suppressing_turbo_broadcasts(&inner) }
    end.call
  end

  # 요청이 하듯이 Current를 채우고 앱의 모델을 부른다.
  def acting_as(user, &block)
    quietly { Current.set(account: user.account, user: user, &block) }
  end

  # 계정 하나와 주인. 앱의 가입(Signup)이 부르는 바로 그 메서드로 만든다(시스템 사용자도 여기서 생긴다).
  def create_account(owner: "Olive")
    identity = Identity.create!(email_address: "#{owner.downcase}@example.com")
    account = Account.create_with_owner(account: { name: "Acme" }, owner: { name: owner, identity: identity })
    [ account, account.users.find_by!(role: :owner) ]
  end

  def create_user(account, name, role: :member)
    account.users.create!(name: name, role: role, identity: Identity.create!(email_address: "#{name.downcase}@example.com"))
  end

  # 이미 공개되어 있던 카드. 초안으로 만든 뒤 상태 열만 바꿔, 공개할 때의 활동 기록과 작업이 시작 상태에 섞이지 않게 한다.
  def create_card(board, title, creator:)
    card = board.cards.create!(title: title, creator: creator, status: :drafted)
    card.update_columns(status: "published")
    card
  end

  # 보드 접근 권한의 씨앗. 앱의 grant_to는 insert_all이라 created_at을 데이터베이스의 시계로 채운다. 시작 상태는 모델로 만든다.
  def give_access(board, user)
    board.accesses.create!(user: user)
  end

  def api_token(user)
    user.identity.access_tokens.create!(permission: :write).raw_token
  end

  # 그 사람의 API 토큰으로 보내는 JSON 요청. 라우팅, 미들웨어(계정 접두사), 인증, 컨트롤러를 모두 지난다.
  def api(verb, path, token:, account:, params: nil)
    quietly do
      public_send(verb, "#{account.slug}#{path}", params: params, headers: { "HTTP_AUTHORIZATION" => "Bearer #{token}" }, as: :json)
    end
    response.status
  end

  # 앞 행동이 남긴 작업이 모두 끝난 뒤의 레코드들. 인자를 이것으로 고르는 행동은 "작업이 다 끝난 뒤에만" 일어난다.
  def when_settled(records)
    pending_jobs.any? ? [] : records.to_a
  end
end
