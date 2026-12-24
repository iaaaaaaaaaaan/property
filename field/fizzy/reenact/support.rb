# 재현 스크립트들이 함께 쓰는 것. Proven은 전혀 쓰지 않는다. 앱 자신의 코드와 실제 시계만 쓴다.
#   cd <앱> && bin/rails runner --skip-executor -e test <스크립트>
# (--skip-executor: 스크립트가 실제 HTTP 요청을 보낸다. 요청이 끝날 때 Rails의 executor가 비우는 것을, 스크립트를 감싼 executor와 섞지 않게 한다.)
# 스크립트는 빈 테스트 DB에서 시작해 걸음을 밟고, 성질마다 "지켜짐/깨짐"을 찍고, 끝나면 DB를 다시 비운다.
# 종료 코드: 0 모두 지켜짐, 1 하나라도 깨짐.
abort "test 환경에서만 실행합니다" unless Rails.env.test?
abort "Proven이 로드되어 있습니다" if defined?(Proven)

require "active_job/test_helper"
require "action_dispatch/testing/integration"

module Reenact
  module_function

  # 모든 표의 모든 행을 지운다(테스트 DB에만). 표 자체와 스키마는 건드리지 않는다.
  def empty_database!
    connection = ActiveRecord::Base.connection
    raise "테스트 DB가 아닙니다" unless connection.pool.db_config.database.to_s.include?("storage/test.sqlite3")

    connection.disable_referential_integrity do
      tables = connection.tables - %w[schema_migrations ar_internal_metadata]
      tables.reject { |name| name.start_with?("search_records_fts") }.each { |name| connection.execute("DELETE FROM #{connection.quote_table_name(name)}") }
      connection.execute("DELETE FROM search_records_fts")
    end
    queue.clear
  end

  def queue
    ActiveJob::Base.queue_adapter.enqueued_jobs
  end

  # 한 시나리오: 빈 DB에서 시작해 블록을 실행하고, 끝나면(중간에 끊겨도) 비운다.
  def scenario(name)
    empty_database!
    Current.reset
    puts "── #{name}"
    yield
  ensure
    Current.reset
    empty_database!
  end

  def step(text)
    puts "   #{text}"
    yield if block_given?
  end

  # 큐에서 기다리는 작업을, 워커가 하듯이 꺼내 실행한다. +only+: 그 이름의 작업만(먼저 들어온 것부터).
  def work(*only)
    count = 0
    while (job = queue.find { |entry| only.empty? || only.include?(entry["job_class"]) })
      queue.delete(job)
      Current.reset
      ActiveJob::Base.execute(job.select { |key, _| key.is_a?(String) })
      count += 1
      raise "작업이 끝나지 않습니다" if count > 500
    end
    count
  end

  # 성질 하나를 확인해 찍는다.
  def check(property, holds, detail = nil)
    @broken = true unless holds
    puts "   #{holds ? "지켜짐" : "✘ 깨짐"}  #{property}#{" — #{detail}" if detail}"
    holds
  end

  # 실제 HTTP 요청(라우팅, 미들웨어, 컨트롤러 전부)을 보내는 통합 테스트 세션.
  def browser
    @browser ||= ActionDispatch::Integration::Session.new(Rails.application)
  end

  def request(verb, account, path, token:, params: nil)
    Current.reset
    browser.send(verb, "#{account.slug}#{path}", params: params, headers: { "HTTP_AUTHORIZATION" => "Bearer #{token}" }, as: :json)
    browser.response.status
  end

  def body
    browser.response.parsed_body
  end

  # 시나리오의 시작에 있어야 할 것들. 증명의 setup과 같은 앱 호출이다.
  def account_with_owner
    identity = Identity.create!(email_address: "olive@example.com")
    account = Account.create_with_owner(account: { name: "Acme" }, owner: { name: "Olive", identity: identity })
    [ account, account.users.find_by!(role: :owner) ]
  end

  def user(account, name, role: :member)
    account.users.create!(name: name, role: role, identity: Identity.create!(email_address: "#{name.downcase}@example.com"))
  end

  def published_card(board, title, creator:)
    board.cards.create!(title: title, creator: creator, status: :published)
  end

  # 처음부터 공개되어 있던 카드(증명의 create_card와 같다): 공개할 때의 활동 기록과 작업이 없다.
  def old_card(board, title, creator:)
    board.cards.create!(title: title, creator: creator, status: :drafted).tap { |card| card.update_columns(status: "published") }
  end

  def token(user)
    user.identity.access_tokens.create!(permission: :write).raw_token
  end

  def as(user, &block)
    Current.set(account: user.account, user: user, &block)
  end

  def finish
    puts @broken ? "결과: 깨짐" : "결과: 모두 지켜짐"
    exit(@broken ? 1 : 0)
  end
end
