# 재현·기준(ground truth) 스크립트가 함께 쓰는 것. Proven은 전혀 쓰지 않는다: 앱의 코드와 Rails의 통합 세션뿐이다.
#   ./run.sh ../reenact/NN-이름.rb      (= cd app && bin/rails runner --skip-executor -e test ../reenact/NN-이름.rb)
abort "test 환경에서만 실행합니다" unless Rails.env.test?
abort "Proven이 로드되어 있습니다" if defined?(::Proven)
require "action_dispatch/testing/integration"
require "json"

# 요청을 여러 번 보내는 스크립트라서, runner가 스크립트 전체를 실행기(executor)로 감싸지 않게 --skip-executor로 실행한다(run.sh).
# 감싼 채로 요청을 보내면 첫 요청이 바깥 실행기를 끝내 버려 Rails 8.2의 Current가 비어 버린다.

ActiveJob::Base.queue_adapter = :test unless ActiveJob::Base.queue_adapter.is_a?(ActiveJob::QueueAdapters::TestAdapter)

module Reenact
  PASSWORD = "secret123456"

  class << self
    def db = ActiveRecord::Base.connection
    def tables = db.select_values("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'message_search_index%'") - %w[ schema_migrations ar_internal_metadata ]

    # 모든 표를 비우고 id를 1부터 다시 센다(스키마·트리거는 그대로).
    def empty!
      db.disable_referential_integrity { tables.each { |table| db.execute("DELETE FROM #{db.quote_table_name(table)}") } }
      db.execute("DELETE FROM message_search_index")
      db.execute("DELETE FROM sqlite_sequence")
      queue.enqueued_jobs.clear
      ActionMailer::Base.deliveries.clear
    end

    # 한 장면: 빈 DB에서 시작해 블록을 실행하고, 끝나면 다시 비운다. 블록은 깨진 것들의 배열을 돌려준다.
    def scene(name)
      empty!
      broken = Array(yield).compact
      puts "#{broken.empty? ? "OK     " : "BROKEN "} #{name}"
      broken.each { |line| puts "          - #{line}" }
      (@broken ||= []).concat(broken)
    ensure
      empty!
    end

    def finish
      puts JSON.generate(violated: @broken.to_a.any?)
      exit(@broken.to_a.any? ? 1 : 0)
    end

    def account = Account.create!(name: "Campfire")
    def user(name, **attributes) = User.create!(name: name, email_address: "#{name}@example.com", password: PASSWORD, **attributes)

    # 사람마다 브라우저 하나. 로그인은 앱의 POST /session으로 한다.
    def browser(user = nil, ip: nil, password: PASSWORD)
      ActionDispatch::Integration::Session.new(Rails.application).tap do |session|
        session.host! "once.campfire.test"
        session.remote_addr = ip if ip
        if user
          session.post "/session", params: { email_address: user.email_address, password: password }
          raise "로그인하지 못했습니다: #{session.response.status}" unless session.response.status == 302
        end
      end
    end

    def queue = ActiveJob::Base.queue_adapter
    def waiting = queue.enqueued_jobs.map { |job| job["job_class"] }

    # 기다리는 작업 가운데 그 종류의 첫 작업을, 워커가 하듯이 꺼내 실행한다.
    def work(job_class)
      entry = queue.enqueued_jobs.find { |job| job["job_class"] == job_class } or raise "큐에 #{job_class}이 없습니다: #{waiting}"
      queue.enqueued_jobs.delete(entry)
      ActiveJob::Base.execute(entry.select { |key, _| key.is_a?(String) })
    end

    def work_all
      work(waiting.first) while waiting.any?
    end
  end
end
