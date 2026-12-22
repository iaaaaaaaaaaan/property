# frozen_string_literal: true

require "digest"
require "set"
require "fileutils"
require "nokogiri"

# Property: Rails 앱 자체를 모델로 삼는 탐색기 (스파이크).
#
#   상태  = 데이터베이스
#   행동  = 앱이 실제로 렌더한 폼을 각 사용자로 제출하는 것
#   판정  = 내장 속성(500 없음, 남의 데이터 불가침, 저장된 레코드는 유효) + 사람이 쓴 불변식
#   반례  = 가장 짧은 행동 열을 그대로 실행되는 통합 테스트로 출력
#
# 행동마다 세이브포인트를 열고 끝나면 되돌려서, 실제 앱 위에서 행동 순서를 체계적으로 나열한다.
module Property
  Action = Struct.new(:verb, :path, :params) do
    def key = [verb, path, params.sort]

    def to_s
      args = params.map { |name, value| "#{name}=#{value}" }.join(", ")
      "#{verb.to_s.upcase} #{path}#{"  #{args}" unless args.empty?}"
    end
  end

  Step = Struct.new(:actor, :action) do
    def to_s = "#{actor.ljust(8)} #{action}"
  end

  Violation = Struct.new(:kind, :key, :message, :trail)

  KINDS = {
    crash: "500",
    read: "읽기 격리",
    write: "쓰기 격리",
    invalid: "유효성",
    invariant: "불변식",
    unsafe_get: "GET 안전성"
  }.freeze

  class << self
    def config = @config ||= Config.new
    def configure = yield(config)
    def explore(**options) = Explorer.new(config, **options).run
  end

  class Config
    attr_reader :invariants

    def initialize
      @invariants = {}
      @label = ->(actor) { actor.id.to_s }
    end

    # 누가 행동하는가. 보통 fixtures의 사용자 전부.
    def actors(&block) = @actors = block
    def label(&block) = @label = block
    # 그 사용자로 로그인하는 방법.
    def sign_in(&block) = @sign_in = block
    # 사람이 소유하는 불변식. 블록이 false를 돌려주면 위반.
    def always(name, &block) = @invariants[name] = block

    def actor_records = @actors.call.to_a
    def label_for(actor) = @label.call(actor).to_s
    def sign_in!(session, actor) = @sign_in.call(session, actor)
  end

  # 앱을 조작하고 관찰하는 창구: 사용자별 세션, DB 스냅샷, 소유자 추론.
  class World
    SKIPPED_TABLES = %w[ schema_migrations ar_internal_metadata ].freeze
    DETAILED_ERRORS = "action_dispatch.show_detailed_exceptions"

    def initialize(config)
      @config = config
      @actors = config.actor_records.to_h { |actor| [config.label_for(actor), actor] }
      @actor_class = @actors.values.first.class
      @sessions = {}
      @owner_paths = {}
    end

    def labels = @actors.keys

    # 처리된 오류(404, 422)를 개발용 디버그 화면 대신 정적 오류 페이지로 받는다. 디버그 화면은 한 번에 수십 ms가 든다.
    def quietly
      settings = Rails.application.env_config
      detailed, settings[DETAILED_ERRORS] = settings[DETAILED_ERRORS], false
      yield
    ensure
      settings[DETAILED_ERRORS] = detailed
    end

    def session(label)
      @sessions[label] ||= ActionDispatch::Integration::Session.new(Rails.application).tap do |session|
        @config.sign_in!(session, @actors.fetch(label))
      end
    end

    # 요청 하나를 실행한다. 앱이 처리하지 못한 예외는 500으로 센다.
    def perform(label, action)
      session(label).public_send(action.verb, action.path, params: action.params)
      [session(label).response.status, nil]
    rescue StandardError => error
      [500, error]
    end

    def body(label) = session(label).response.body
    def location(label) = session(label).response.location

    def snapshot_cookies
      @sessions.transform_values { |session| session.cookies.instance_variable_get(:@cookies).dup }
    end

    def restore_cookies(saved)
      saved.each { |label, cookies| @sessions[label].cookies.instance_variable_set(:@cookies, cookies.dup) }
    end

    # { 테이블 => { id => 행 } }. 타임스탬프 값은 유무만 남겨 잡음을 없앤다.
    def snapshot
      tables.to_h do |table|
        rows = connection.select_all("SELECT * FROM #{connection.quote_table_name(table)}").to_a
        [table, rows.to_h { |row| [row["id"], normalize(table, row)] }]
      end
    end

    def fingerprint(snapshot)
      Digest::MD5.hexdigest(snapshot.map { |table, rows| [table, rows.sort_by { |id, _| id.to_s }] }.inspect)
    end

    def changes(before, after)
      tables.flat_map do |table|
        was, now = before[table], after[table]
        created = (now.keys - was.keys).map { |id| [table, id, :created] }
        deleted = (was.keys - now.keys).map { |id| [table, id, :deleted] }
        updated = (was.keys & now.keys).reject { |id| was[id] == now[id] }.map { |id| [table, id, :updated] }
        created + updated + deleted
      end
    end

    def model_for(table)
      @models ||= ActiveRecord::Base.descendants.reject(&:abstract_class?).index_by(&:table_name)
      @models[table]
    end

    def record(table, id) = model_for(table)&.find_by(id: id)

    # 스냅샷에 있는 모든 행의 소유자. { [테이블, id] => 사용자 라벨 }
    def owners(snapshot)
      snapshot.each_with_object({}) do |(table, rows), owners|
        next unless (model = model_for(table)) && owner_path(model)
        model.where(id: rows.keys).each { |record| owners[[table, record.id]] = owner_of(record) }
      end
    end

    # belongs_to를 따라 행위자 모델까지 가는 가장 짧은 길로 소유자를 추론한다.
    def owner_of(record)
      path = owner_path(record.class) or return
      owner = path.reduce(record) { |current, association| current&.public_send(association) }
      owner && @actors.key(owner)
    end

    def dictionary(column)
      tables.flat_map do |table|
        next [] unless connection.columns(table).any? { |c| c.name == column && c.type == :string }
        connection.select_values("SELECT DISTINCT #{column} FROM #{table} ORDER BY 1 LIMIT 5")
      end.uniq
    end

    private
      def connection = ActiveRecord::Base.connection
      def tables = @tables ||= (connection.tables - SKIPPED_TABLES).sort

      def normalize(table, row)
        @datetimes ||= {}
        datetimes = @datetimes[table] ||= connection.columns(table).select { |c| c.type == :datetime }.map(&:name)
        row.except("created_at", "updated_at").to_h { |name, value| [name, datetimes.include?(name) ? !value.nil? : value] }
      end

      def owner_path(model)
        return @owner_paths[model] if @owner_paths.key?(model)

        @owner_paths[model] = find_owner_path(model)
      end

      def find_owner_path(model)
        return [] if model == @actor_class

        queue, seen = [[model, []]], Set[model]
        until queue.empty?
          current, path = queue.shift
          current.reflect_on_all_associations(:belongs_to).each do |reflection|
            next if reflection.polymorphic?
            return path + [reflection.name] if reflection.klass == @actor_class
            queue << [reflection.klass, path + [reflection.name]] if seen.add?(reflection.klass)
          end
        end
        nil
      end
  end

  # 판정 기준. 탐색기와 생성된 반례 테스트가 같은 코드를 쓴다.
  class Checker
    def initialize(config, world)
      @config = config
      @world = world
    end

    # offered: 앱이 이 행동(폼이나 링크)을 이 사용자에게 보여 준 적이 있는가.
    # 보여 준 행동으로 남의 행을 바꾸는 것은 앱이 허용한 공유이므로 격리 위반으로 보지 않는다.
    def check(label, action, status, error, before, after, owners, offered)
      found = []
      route = route_of(action)

      if status >= 500
        reason = error ? "#{error.class}: #{error.message.lines.first.to_s.strip[0, 120]}" : "status #{status}"
        found << Violation.new(:crash, [route, error&.class&.name], "#{route} 가 예외로 끝남 (#{reason})")
      end

      if action.verb == :get
        found << Violation.new(:unsafe_get, route, "GET #{route} 가 데이터를 바꿈") if after != before
        if !offered && status.between?(200, 299) && (stranger = page_owner(action)) && stranger != label
          found << Violation.new(:read, route, "#{label} 가 #{stranger} 소유의 #{route} 페이지를 200으로 받음")
        end
        return found
      end

      changes = @world.changes(before, after)
      return found if changes.empty?

      changes.each do |table, id, change|
        owner = change == :created ? owner_now(table, id) : owners[[table, id]]
        next if offered || owner.nil? || owner == label
        found << Violation.new(:write, [route, table], "#{label} 의 요청이 #{owner} 소유의 #{table} 행을 바꿈 (#{change})")
      end

      changes.each do |table, id, change|
        next if change == :deleted
        record = @world.record(table, id)
        next if record.nil? || record.valid?
        found << Violation.new(:invalid, [record.class.name, record.errors.attribute_names],
          "저장된 #{record.class.name} 가 더는 유효하지 않음 (#{record.errors.full_messages.join(', ')})")
      end

      @config.invariants.each do |name, invariant|
        found << Violation.new(:invariant, name, name) unless invariant.call
      end

      found
    end

    def broken_invariants = @config.invariants.reject { |_, invariant| invariant.call }.keys

    private
      def route_of(action)
        route = Rails.application.routes.recognize_path(action.path, method: action.verb)
        "#{route[:controller]}##{route[:action]}"
      rescue ActionController::RoutingError
        action.path
      end

      def owner_now(table, id)
        record = @world.record(table, id)
        record && @world.owner_of(record)
      end

      # 경로가 가리키는 레코드의 소유자. /orders/:id 이면 Order.find(id)의 소유자.
      def page_owner(action)
        route = Rails.application.routes.recognize_path(action.path, method: :get)
        model = route[:controller].classify.safe_constantize
        return unless route[:id] && model.respond_to?(:find_by)
        record = model.find_by(id: route[:id])
        record && @world.owner_of(record)
      rescue ActionController::RoutingError
        nil
      end
  end

  # 앱이 누구에게 어떤 행동을 보여 줬는지. 탐색 경로를 따라 누적된다.
  class Offers
    attr_reader :by_key, :viewers

    def initialize(by_key = {}, viewers = {})
      @by_key = by_key
      @viewers = viewers
    end

    def actions = by_key.values
    def offered?(label, action) = viewers[action.key]&.include?(label) || false

    def add(label, action)
      by_key[action.key] ||= action
      (viewers[action.key] ||= Set.new) << label
    end

    def +(other)
      Offers.new(by_key.merge(other.by_key), viewers.merge(other.viewers) { |_, earlier, now| earlier | now })
    end
  end

  # 렌더된 HTML에서 다음에 할 수 있는 행동을 뽑는다.
  class Discovery
    BOUNDARY_NUMBERS = %w[ 0 -1 2147483648 9223372036854775808 ].freeze

    def initialize(world, page_limit: 30)
      @world = world
      @page_limit = page_limit
    end

    # 현재 상태에서 각 사용자가 링크를 따라가며 보는 페이지와 폼을 모은다.
    # [ { 사용자 => 페이지 경로 집합 }, 앱이 보여 준 행동들(Offers) ]
    def call
      offers = Offers.new
      pages = @world.labels.to_h do |label|
        seen, queue = Set.new, ["/"]
        while (path = queue.shift) && seen.size < @page_limit
          next unless seen.add?(path)
          status, = @world.perform(label, Action.new(:get, path, {}))
          queue << URI(@world.location(label)).path if status.between?(300, 399)
          next unless status == 200

          document = Nokogiri::HTML5.parse(@world.body(label))
          document.css("a[href]").each { |link| queue << link["href"] if link["href"].start_with?("/") }
          document.css("form").each { |form| form_actions(form, path).each { |action| offers.add(label, action) } }
        end
        [label, seen]
      end
      [pages, offers]
    end

    private
      # 폼 하나에서 기본 제출 한 번과, 필드 하나씩만 경계값으로 바꾼 제출들을 만든다.
      def form_actions(form, page)
        verb = (form["method"] || "get").downcase.to_sym
        fields = {}

        form.css("input, select, textarea").each do |element|
          name = element["name"]
          next if name.nil? || name.empty? || name == "authenticity_token"

          type = element.name == "input" ? (element["type"] || "text") : element.name
          case type
          when "hidden"
            name == "_method" ? verb = element["value"].downcase.to_sym : fields[name] = [element["value"].to_s, []]
          when "submit", "button", "checkbox", "radio", "file"
            next
          when "number"
            default = element["value"].to_s.empty? ? "1" : element["value"]
            nearby = form.text.scan(/\d+/).map(&:to_i).select { |n| n.between?(1, 100) }.map { |n| (n + 1).to_s }
            fields[name] = [default, (BOUNDARY_NUMBERS + nearby).uniq - [default]]
          when "select"
            options = element.css("option").map { |option| option["value"] || option.text }
            fields[name] = [options.first.to_s, options.drop(1)]
          else
            words = @world.dictionary(name[/(\w+)\]?\z/, 1])
            default = element["value"].to_s.empty? ? (words.first || "x") : element["value"]
            fields[name] = [default, (words + [""]).uniq - [default]]
          end
        end
        return [] if verb == :get

        path = form["action"].to_s.empty? ? page : form["action"]
        base = fields.transform_values(&:first)
        variants = fields.flat_map { |name, (_, others)| others.map { |value| base.merge(name => value) } }
        [base, *variants].map { |params| Action.new(verb, path, params) }
      end
  end

  class Explorer
    def initialize(config, depth: 2, budget: 20_000, output: "test/counterexamples")
      @config = config
      @depth = depth
      @budget = budget
      @output = output
    end

    def run
      Rails.application.eager_load!
      @world = World.new(@config)
      @checker = Checker.new(@config, @world)
      @discovery = Discovery.new(@world)
      @found = {}
      @seen = {}
      @stats = Hash.new(0)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      already_broken = @checker.broken_invariants
      @world.quietly { explore([], @world.snapshot) }

      @stats[:seconds] = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(1)
      Report.new(@found.values, @stats, already_broken, @depth).tap { |report| report.write_tests(@output) }
    end

    private
      def explore(trail, state, offers = Offers.new)
        fingerprint = @world.fingerprint(state)
        return if (@seen[fingerprint] || Float::INFINITY) <= trail.size

        @stats[:states] += 1 unless @seen.key?(fingerprint)
        @seen[fingerprint] = trail.size

        owners = @world.owners(state)
        # 지금 화면의 폼뿐 아니라, 지나온 화면에 남아 있던 폼도 다시 제출한다 (두 번 누르기, 열어 둔 탭).
        offers = look_around(trail, state, owners, offers)
        return if trail.size >= @depth

        @world.labels.each do |label|
          offers.actions.each do |action|
            return if @stats[:actions] >= @budget

            branch do
              status, error = @world.perform(label, action)
              @stats[:actions] += 1
              after = @world.snapshot
              steps = trail + [Step.new(label, action)]
              offered = offers.offered?(label, action)
              record(@checker.check(label, action, status, error, state, after, owners, offered), steps)
              explore(steps, after, offers) if after != state
            end
          end
        end
      end

      # 이 상태에서 보이는 페이지를 모두 열어 보고, 한 사용자가 본 페이지는 다른 사용자로도 열어 본다.
      def look_around(trail, state, owners, offers)
        pages, seen = @discovery.call
        every_page = pages.values.reduce(Set.new, :|)

        @world.labels.each do |label|
          every_page.each do |path|
            action = Action.new(:get, path, {})
            status, error = @world.perform(label, action)
            @stats[:gets] += 1
            offered = pages[label].include?(path)
            record(@checker.check(label, action, status, error, state, state, owners, offered), trail + [Step.new(label, action)])
          end
        end

        if @world.snapshot != state
          record([Violation.new(:unsafe_get, :crawl, "페이지를 여는 것만으로 데이터가 바뀜")], trail)
        end
        offers + seen
      end

      def record(violations, steps)
        violations.each do |violation|
          key = [violation.kind, violation.key]
          next if @found[key] && @found[key].trail.size <= steps.size
          violation.trail = steps
          @found[key] = violation
        end
      end

      # 세이브포인트 안에서 실행하고 되돌린다. joinable: false 라야 앱의 after_commit이 평소처럼 돈다.
      def branch
        cookies = @world.snapshot_cookies
        ActiveRecord::Base.transaction(requires_new: true, joinable: false) do
          yield
          raise ActiveRecord::Rollback
        end
      ensure
        @world.restore_cookies(cookies)
      end
  end

  class Report
    attr_reader :violations, :stats

    def initialize(violations, stats, already_broken, depth)
      @violations = violations.sort_by { |v| [v.trail.size, KINDS.keys.index(v.kind), v.message] }
      @stats = stats
      @already_broken = already_broken
      @depth = depth
    end

    def ok? = violations.empty? && @already_broken.empty?

    def to_s
      lines = ["", "property: 깊이 #{@depth}, 상태 #{stats[:states]}개, 행동 #{stats[:actions]}회, " \
                   "페이지 열람 #{stats[:gets]}회, #{stats[:seconds]}초"]
      @already_broken.each { |name| lines << "시작 상태(fixtures)에서 이미 깨진 불변식: #{name}" }
      lines << (violations.empty? ? "위반 없음" : "위반 #{violations.size}건")
      violations.each_with_index do |violation, index|
        lines << "" << "#{index + 1}. [#{KINDS.fetch(violation.kind)}] #{violation.message}"
        violation.trail.each { |step| lines << "     #{step}" }
        lines << "   재현: bin/rails test #{test_path(index)}" if @output
      end
      lines.join("\n")
    end

    # 반례를 그대로 실행되는 통합 테스트로 쓴다. 앱을 고치면 통과한다.
    def write_tests(directory)
      @output = directory
      FileUtils.rm_rf(directory)
      return if violations.empty?

      FileUtils.mkdir_p(directory)
      violations.each_with_index do |violation, index|
        File.write(test_path(index), test_source(violation, index))
      end
    end

    private
      def test_path(index) = File.join(@output, format("counterexample_%02d_test.rb", index + 1))

      def test_source(violation, index)
        *setup, last = violation.trail.map { |step| act_line(step) }
        <<~RUBY
          require "test_helper"

          # property가 찾은 반례입니다. 이 파일은 고치지 말고, 테스트가 통과하도록 앱을 고치세요.
          class Counterexample#{format("%02d", index + 1)}Test < ActionDispatch::IntegrationTest
            include Property::TestHelper

            test #{"[#{KINDS.fetch(violation.kind)}] #{violation.message}".inspect} do
          #{setup.map { |line| "    #{line}" }.join("\n")}
              assert_holds { #{last} }
            end
          end
        RUBY
      end

      def act_line(step)
        action = step.action
        params = action.params.empty? ? "" : ", #{action.params.inspect}"
        "act #{step.actor.inspect}, :#{action.verb}, #{action.path.inspect}#{params}"
      end
  end

  # 생성된 반례 테스트가 쓰는 두 메서드.
  module TestHelper
    def act(label, verb, path, params = {})
      action = Action.new(verb, path, params)
      pages, seen = Discovery.new(property_world).call
      @property_offers = (@property_offers || Offers.new) + seen
      @property_offered = verb == :get ? pages[label].include?(path) : @property_offers.offered?(label, action)
      @property_step = [label, action]
      @property_result = property_world.perform(label, action)
    end

    # 블록 안의 단계가 어떤 속성도 깨지 않아야 한다.
    def assert_holds
      before = property_world.snapshot
      owners = property_world.owners(before)
      yield
      after = property_world.snapshot
      found = Checker.new(Property.config, property_world)
        .check(*@property_step, *@property_result, before, after, owners, @property_offered)
      assert found.empty?, found.map { |violation| "[#{KINDS.fetch(violation.kind)}] #{violation.message}" }.join("\n")
    end

    private
      def property_world = @property_world ||= World.new(Property.config)
  end
end
