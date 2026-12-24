# frozen_string_literal: true

require "minitest/assertions"
require "active_support/test_case" # runs the hooks Rails keeps for its own tests
require "active_support/testing/assertions"
require "active_support/testing/error_reporter_assertions"
require "active_support/testing/file_fixtures"
require "active_support/testing/constant_stubbing"
require "active_record/testing/query_assertions"
require "action_dispatch/testing/integration"

module Proven
  # Base class of every proof. A proof describes a small world - how it starts and
  # what can happen in it - and what must always be true there:
  #
  #   class TransferProof < Proven::Proof
  #     setup do
  #       @alice = Account.create!(user: User.create!(name: "alice"), balance: 5)
  #     end
  #
  #     action :transfer, from: Account, to: Account, amount: 0..6 do |from:, to:, amount:|
  #       TransferFunds.call(source: from, destination: to, amount: amount)
  #     rescue TransferFunds::Rejected
  #       # a refusal is fine
  #     end
  #
  #     always "잔액은 음수가 되지 않는다" do
  #       Account.where("balance < 0").none?
  #     end
  #   end
  #
  # Blocks run on a fresh instance each time, like test methods, with Minitest and
  # Rails integration helpers (assert_equal, get, post, assert_response, ...).
  class Proof
    Action = Struct.new(:name, :domains, :block)
    # +watch+ and +rule+ belong to a step property (kind :step): the block that
    # reads what is compared from one side of a step to the other, and, for
    # never_decreases / never_increases, which comparison that is (+block+ is then
    # the watch block itself: there is no other).
    Property = Struct.new(:kind, :description, :block, :watch, :rule)

    # What each kind of property is called where the developer wrote it.
    WORDS = { always: "always", sometimes: "sometimes", bound: "bound", step: "every_step" }.freeze

    # +tokens+: the proof takes what the app makes of random bytes for values
    # that are unlike any other and nothing more (see opaque_tokens).
    Definition = Struct.new(:setups, :actions, :properties, :budget, :clock, :tokens) do
      def self.blank
        new([], [], [], {}, nil, false)
      end

      # This definition, followed by what a subclass adds to it.
      def +(other)
        Definition.new(
          setups + other.setups, actions + other.actions, properties + other.properties,
          budget.merge(other.budget), other.clock || clock, other.tokens || tokens
        )
      end

      def action(name)
        actions.find { |action| action.name == name } or raise EngineError, "행동 #{name}을 찾을 수 없습니다."
      end

      def of(kind)
        properties.select { |property| property.kind == kind }
      end

      # How much has been declared so far. Changes whenever something is added.
      def mark
        [setups.size, actions.size, properties.size, budget.dup, clock, tokens]
      end

      # A subclass and its parent are written at different times, so two of them can
      # end up declaring the same thing without either noticing.
      def validate!(label)
        repeated = actions.map(&:name).tally.find { |_, count| count > 1 }
        raise DefinitionError, "#{label}: 행동 #{repeated.first}이 두 번 정의되었습니다." if repeated

        repeated = properties.map { |property| [property.kind, property.description] }.tally.find { |_, count| count > 1 }
        raise DefinitionError, "#{label}: #{WORDS.fetch(repeated.first.first)} #{repeated.first.last.inspect}이 두 번 정의되었습니다." if repeated
      end
    end

    # Minitest keeps its count here; Rails' integration helpers reach it via super.
    module AssertionCount
      def assertions
        @assertions ||= 0
      end

      def assertions=(count)
        @assertions = count
      end
    end

    # What a Rails integration test has at hand, a proof's blocks have too.
    include AssertionCount
    include Minitest::Assertions
    include ActiveSupport::Testing::Assertions
    include ActiveSupport::Testing::ErrorReporterAssertions
    include ActiveSupport::Testing::FileFixtures
    include ActiveSupport::Testing::ConstantStubbing
    include ActiveSupport::Testing::Deprecation
    include ActiveRecord::Assertions::QueryAssertions
    include ActionDispatch::Integration::Runner
    include ActionDispatch::TestProcess::FixtureFile
    # Only for the frameworks the app itself has loaded.
    include ActiveJob::TestHelper if defined?(::ActiveJob)
    include ActionMailer::TestHelper if defined?(::ActionMailer)

    self.file_fixture_path = ::Rails.root.join("test/fixtures/files").to_s if defined?(::Rails) && ::Rails.root

    # Instance variables the helpers above keep for themselves. They are never part
    # of a proof's state. Each comes with the kind of value the helpers put there
    # (a class name; nil for "nothing but nil"). Anything else in one of them was
    # put there by the proof, and would not reach the next block.
    FRAMEWORK_VARIABLES = {
      :@assertions => "Integer",
      :@integration_session => "ActionDispatch::Integration::Session",
      :@app => nil,
      :@root_session => "Proven::Proof",
      :@controller => "AbstractController::Base",
      :@request => "ActionDispatch::Request",
      :@response => "ActionDispatch::Response",
      :@html_document => "Nokogiri::XML::Node",
      :@selected => nil,
      :@routes => "ActionDispatch::Routing::RouteSet",
      :@original_routes => "ActionDispatch::Routing::RouteSet"
    }.freeze

    LIBRARY = File.expand_path("..", __dir__)

    class << self
      # Where the class was written. Known for classes without a name, too.
      attr_reader :source_file, :source_line

      # The proof file the runner is loading right now (kept on Proven::Proof itself).
      attr_accessor :loading

      # The lines of that file on which the clock was read while it was being
      # loaded (see Clock.overhear); nil when nobody listens.
      attr_accessor :clock_lines

      # Every proof class there is, in the order they were made. Ruby itself only
      # remembers subclasses for as long as something else holds on to them: a proof
      # made in a loop (Class.new(Proven::Proof) { ... }) and kept nowhere would be
      # gone at the next garbage collection, and with it everything it was to verify.
      def all
        Proof.instance_variable_get(:@all) || Proof.instance_variable_set(:@all, [])
      end

      # What this proof is made of, in words that can be compared between two
      # processes that each read the proof files for themselves.
      def declared
        made = definition
        made.properties.map { |property| "#{property.kind} #{property.description.inspect}" } +
          made.actions.map { |action| "action #{action.name}(#{action.domains.keys.join(", ")})" } +
          ["setup #{made.setups.size}개"]
      end

      # What this class itself declares.
      def own
        @own ||= Definition.blank
      end

      # Everything a proof of this class is made of: what its ancestors declare, then
      # what it declares itself. Put together when asked, so that it does not matter
      # in which order a parent and its subclasses were written.
      def definition
        (superclass.respond_to?(:definition) ? superclass.definition : Definition.blank) + own
      end

      # How the world starts. Runs against an empty database, like a test's setup.
      def setup(&block)
        raise DefinitionError, "setup에는 블록이 필요합니다." unless block

        own.setups << block
      end

      # Something that can happen. Each keyword names an argument and the values it
      # can take; the block is run for every combination, in every reachable state.
      def action(name, **domains, &block)
        name = name.to_sym
        raise DefinitionError, "행동 #{name}에는 블록이 필요합니다." unless block
        raise DefinitionError, "행동 #{name}이 두 번 정의되었습니다." if definition.actions.any? { |action| action.name == name }

        timed = timed_at(caller_locations(1, 1).first, block)
        built = domains.to_h { |argument, spec| [argument, Domain.build(name, argument, spec, timed: timed)] }
        own.actions << Action.new(name, built, block)
      end

      # "file:line" if the clock was read while the arguments of the declaration
      # at +frame+ were being worked out - between the line it begins on and the
      # line its block begins on. What was made of that reading was made once, when
      # the file was read, and stays what it was however far the world travels.
      def timed_at(frame, block)
        lines = Proof.clock_lines
        return nil if lines.nil? || lines.empty? || frame.nil? || frame.absolute_path != Proof.loading

        last =
          begin
            RubyVM::AbstractSyntaxTree.of(block).first_lineno
          rescue StandardError, NotImplementedError, NameError
            frame.lineno
          end
        line = lines.find { |read| read.between?(frame.lineno, last) }
        line && "#{frame.absolute_path.delete_prefix("#{Dir.pwd}/")}:#{line}"
      end
      private :timed_at

      # Must be true in every state the world can reach.
      def always(description, &block)
        property(:always, description, block)
      end

      # Must be true in at least one state the world can reach.
      def sometimes(description, &block)
        property(:sometimes, description, block)
      end

      # Must hold across every step the world can take, whether an action or a job
      # that runs: +watch+ is read before the step and again after it, and the block
      # is handed both and answers true or false.
      #
      #   every_step "배송된 주문은 계속 배송된 채다", watch: -> { Order.shipped.ids } do |was, now|
      #     (was - now).empty?
      #   end
      def every_step(description, watch: nil, &block)
        unless watch.is_a?(Proc)
          raise DefinitionError,
            "every_step #{description.to_s.inspect}: watch:에 걸음 전과 뒤에 읽을 값을 돌려주는 블록을 주세요" \
            "(예: every_step \"...\", watch: -> { Order.pluck(:id, :status).to_h } do |was, now| ... end)."
        end

        property(:step, description, block, watch: watch)
      end

      # The value of the block is never smaller after a step than it was before it.
      # Numbers, times, dates and durations go by their size; of a Set, nothing
      # that was in it is missing afterwards; of a hash, no key is missing and no
      # key's value is smaller (see Runtime#at_least).
      def never_decreases(description, **options, &block)
        property(:step, description, measured(:never_decreases, description, options, block), watch: block, rule: :never_decreases)
      end

      # The value of the block is never greater after a step than it was before it.
      # (Of a Set or a hash: nothing is added, and no key's value is greater.)
      def never_increases(description, **options, &block)
        property(:step, description, measured(:never_increases, description, options, block), watch: block, rule: :never_increases)
      end

      # The block of never_decreases / never_increases returns the value to be
      # watched and takes nothing: the comparing is done for it. Written the way
      # every_step is written, it would be handed nothing and compare nothing.
      def measured(rule, description, options, block)
        how = "#{rule} #{description.to_s.inspect}: 블록이 돌려주는 값을 걸음 전과 뒤에 읽어 견줍니다. 값만 돌려주세요" \
          "(예: #{rule} \"...\" do Account.sum(:balance) end). 두 값을 직접 견주려면 every_step을 쓰세요" \
          "(every_step \"...\", watch: -> { ... } do |was, now| ... end)."
        raise DefinitionError, "#{how} (받은 것: #{options.keys.map { |name| "#{name}:" }.join(", ")})" if options.any?
        raise DefinitionError, "#{how} (받은 것: 인자를 받는 블록)" if block && block.arity != 0 && block.parameters.any? { |kind, _| kind != :block }

        block
      end
      private :measured

      # Limits the world: states where the block is false are neither explored nor
      # checked. A verdict that depended on such a limit says so.
      def bound(description, &block)
        property(:bound, description, block)
      end

      # Stop exploring after this many states or seconds; the verdict is then "모름".
      def budget(states: nil, seconds: nil)
        if states
          raise DefinitionError, "budget states:에는 1 이상의 정수를 주세요(받은 것: #{states.inspect})." unless states.is_a?(Integer) && states.positive?

          own.budget[:states] = states
        end
        if seconds
          raise DefinitionError, "budget seconds:에는 0보다 큰 수를 주세요(받은 것: #{seconds.inspect})." unless seconds.is_a?(Numeric) && seconds.positive?

          own.budget[:seconds] = seconds.to_f
        end
      end

      # The second the clock starts in (a fraction of a second is dropped). Defaults
      # to the moment the run starts.
      def clock(time)
        unless time.is_a?(Time) || time.is_a?(DateTime)
          raise DefinitionError, "clock에는 시각을 주세요(예: Time.utc(2027, 1, 1)). 받은 것: #{time.inspect}"
        end

        own.clock = time.to_time.utc
      end

      # Says that the app makes nothing of which value it is when it draws a
      # token at random (SecureRandom.hex, has_secure_token, a UUID), salts a
      # password (has_secure_password) or encrypts something: each such value is
      # a new one, unlike every other, and what it looks like decides nothing.
      #
      # Without this, a world in which such a value is kept cannot be proved: it
      # is another world every time it is run. With it, Proven gives a step the
      # same random bytes whenever it takes that step again, and checks what it
      # can of the assumption by walking the world once more with other bytes
      # (see Tokens). What is proved is proved under this assumption, and says so.
      def opaque_tokens
        own.tokens = true
      end

      def runnable?
        definition.properties.any? { |property| property.kind != :bound } || definition.actions.any?
      end

      # What to call this proof in a report.
      def label
        name || "이름 없는 증명(#{File.basename(source_file.to_s)}:#{source_line}#{", #{@ordinal}번째" if @ordinal.to_i > 1})"
      end

      # Words a test would use here. Ignoring them silently would leave a proof that
      # checks less than its author believes.
      def test(*)
        raise DefinitionError,
          "test는 Proven에서 쓰지 않습니다. 언제나 참이어야 하는 것은 always \"...\" do ... end, " \
          "일어날 수 있어야 하는 것은 sometimes, 일어날 수 있는 일은 action으로 적어 주세요."
      end

      def teardown(*)
        raise DefinitionError, "teardown은 쓰지 않습니다. 데이터베이스와 시계는 Proven이 걸음마다 되돌립니다."
      end

      def fixtures(*)
        raise DefinitionError,
          "fixtures는 쓰지 않습니다. 증명의 세계는 빈 데이터베이스에서 시작하고, 처음에 있어야 할 것은 setup do ... end 안에서 만듭니다" \
          "(세계의 시작이 증명 파일에 전부 보이도록)."
      end

      def method_added(name)
        super
        if name == :setup || name == :teardown
          raise DefinitionError,
            "def #{name}은 실행되지 않습니다. #{name == :setup ? "setup do ... end 블록으로 적어 주세요." : "teardown은 필요 없습니다(Proven이 걸음마다 되돌립니다)."}"
        end
        return unless name.to_s.start_with?("test_")

        raise DefinitionError, "def #{name}은 실행되지 않습니다. always / sometimes / action으로 적어 주세요."
      end

      def inherited(subclass)
        super
        Proof.all << subclass
        frames = caller_locations(1)
        loading = Proof.loading
        frame = frames.find { |candidate| candidate.absolute_path == loading } if loading
        frame ||= frames.find { |candidate| candidate.absolute_path && !candidate.absolute_path.start_with?(LIBRARY) }
        subclass.instance_variable_set(:@source_file, loading || frame&.absolute_path)
        subclass.instance_variable_set(:@source_line, frame&.lineno)
        Proven.proof_files[subclass.source_file] = true if subclass.source_file
        # Proofs built in a loop are born on the same line. They are told apart by
        # the order in which they were made, which is the same every time the file is read.
        places = (Proof.instance_variable_get(:@places) || Proof.instance_variable_set(:@places, Hash.new(0)))
        subclass.instance_variable_set(:@ordinal, places[[loading || frame&.absolute_path, frame&.lineno]] += 1)
      end

      private
        def property(kind, description, block, watch: nil, rule: nil)
          word = rule || WORDS.fetch(kind)
          description = description.to_s.strip
          raise DefinitionError, "#{word}에는 설명이 필요합니다." if description.empty?
          raise DefinitionError, "#{word} #{description.inspect}에는 블록이 필요합니다." unless block
          if definition.properties.any? { |existing| existing.kind == kind && existing.description == description }
            raise DefinitionError, "#{word} #{description.inspect}이 두 번 정의되었습니다."
          end

          own.properties << Property.new(kind, description, block, watch, rule)
        end
    end

    def app
      ::Rails.application
    end

    # Every request of every browser of a proof goes through its session's
    # #process. What the app answered is noted there, as part of how the step went
    # (see Runtime::Outcome#seen). Only Proven's own session object is touched.
    module Watched
      def process(...)
        status = super
        Runtime.current&.observe(response)
        status
      end
    end

    def create_session(app)
      super.extend(Watched)
    end

    # The answer to a request belongs to the block that sent it. What goes on to
    # the next block is what the app and the browser hold - rows, cookies, the
    # session - not what was last said to one client. A Rails test that follows a
    # redirect, or asserts on the response, further down the same test method
    # becomes a block that does so right after its request.
    def follow_redirect!(...)
      no_request!("follow_redirect!") if @response.nil?
      super
    end

    def assert_response(...)
      no_request!("assert_response") if @response.nil?
      super
    end

    def assert_redirected_to(...)
      no_request!("assert_redirected_to") if @response.nil?
      super
    end

    private def no_request!(name)
      file = self.class.source_file
      frame = caller_locations(2).find { |candidate| candidate.absolute_path == file }
      raise DefinitionError,
        "#{name}#{" (#{frame.absolute_path.delete_prefix("#{::Rails.root}/")}:#{frame.lineno})" if frame}: 이 블록에서는 아직 요청을 보내지 않았습니다. 응답은 요청을 보낸 그 블록 안에서만 " \
        "볼 수 있습니다(다음 블록으로 이어지는 것은 쿠키와 세션, 인스턴스 변수입니다). 요청, 그 응답에 대한 단언, follow_redirect!를 " \
        "한 블록 안에 함께 적으세요."
    end

    # Rails' block assertions (assert_difference, assert_changes, ...) reach for
    # these two when their block raises, to log a hint. There is no test log here.
    def name
      self.class.label
    end

    private def tagged_logger
      nil
    end

    # Every Minitest and Rails assertion ends up here. A failure is remembered even
    # if something keeps it from ending the block (a broad rescue, another thread).
    def assert(test, message = nil)
      super
    rescue Minitest::Assertion => failure
      Runtime.current&.note_failure(failure)
      raise
    end

    # An assertion failure the block asked for is not a failure.
    def assert_raises(*expected, &block)
      runtime = Runtime.current
      mark = runtime&.failures_noted
      raised = super
      runtime&.forget_failures_since(mark) if raised.is_a?(Minitest::Assertion)
      raised
    end

    # The names Rails gives Minitest's assertions (see ActiveSupport::TestCase).
    alias_method :assert_raise, :assert_raises
    alias_method :assert_not_empty, :refute_empty
    alias_method :assert_not_equal, :refute_equal
    alias_method :assert_not_in_delta, :refute_in_delta
    alias_method :assert_not_in_epsilon, :refute_in_epsilon
    alias_method :assert_not_includes, :refute_includes
    alias_method :assert_not_instance_of, :refute_instance_of
    alias_method :assert_not_kind_of, :refute_kind_of
    alias_method :assert_no_match, :refute_match
    alias_method :assert_not_nil, :refute_nil
    alias_method :assert_not_operator, :refute_operator
    alias_method :assert_not_predicate, :refute_predicate
    alias_method :assert_not_respond_to, :refute_respond_to
    alias_method :assert_not_same, :refute_same

    # Which jobs have been performed is a record of the past, not part of a state.
    # An action can ask about the jobs it performed itself; a check cannot ask at all.
    if method_defined?(:performed_jobs)
      def performed_jobs
        if Runtime.current&.looking?
          Runtime.current.peeked(
            "실행된 작업의 기록(performed_jobs)을 보려고 했습니다. 지나간 일의 기록은 상태가 아니어서 확인 블록에서는 볼 수 없습니다. " \
            "작업은 그것을 실행하는 행동 안에서 단언하세요"
          )
        end
        super
      end
    end

    # Moves the clock (see Clock) into the second of +time+; it goes on from there
    # by a microsecond a reading, as it always does. As in a Rails test, the
    # fraction of a second is dropped unless with_usec is given; with it, the
    # clock is put past +time+ (into the next second, if it has not been read
    # often enough to be past +time+ within the same one). With a block, the clock
    # goes back to the second it was in when the block ends; what it has read in
    # between stays read. Only setup and actions may leave the clock moved.
    def travel(duration, with_usec: false, &block)
      travel_to(Runtime.current.clock.now + duration, with_usec: with_usec, &block)
    end

    def travel_to(time, with_usec: false)
      time = time.midnight if time.is_a?(Date) && !time.is_a?(DateTime)
      time = Time.zone.parse(time) if time.is_a?(String)
      unless time.respond_to?(:to_time) && (time = time.to_time).is_a?(Time)
        raise DefinitionError, "travel_to에는 시각을 주세요(받은 것: #{time.inspect})."
      end

      clock = Runtime.current.clock
      before = clock.base
      with_usec ? clock.pass(time) : clock.travel_to(time)
      clock.went
      return unless block_given?

      begin
        yield
      ensure
        clock.travel_to(Time.at(before))
      end
    end

    # A clock that stood still would hand the same time to everything read from it,
    # and rows written one after the other would be twins. No real run is like that.
    def freeze_time
      raise DefinitionError,
        "freeze_time은 쓸 수 없습니다. Proven의 시계는 멈추지 않습니다: 읽을 때마다 1마이크로초씩 흐르고(그래서 나중에 쓴 행이 더 나중 시각을 갖습니다), " \
        "travel / travel_to로만 크게 움직입니다. 같은 시각을 두 번 쓰려면 변수에 담아 쓰고(now = Time.current), " \
        "시각을 비교하는 단언은 '같다' 대신 '이전이다/이후다'나 초 단위 비교로 적으세요."
    end

    def travel_back
      raise DefinitionError, "travel_back / unfreeze_time은 쓸 수 없습니다. Proven의 시계는 걸음마다 Proven이 맞춰 놓습니다."
    end
    alias unfreeze_time travel_back

    # The class names of the jobs waiting on the queue right now. Lets a property
    # speak about settled states only: `pending_jobs.any? || everything_adds_up?`
    def pending_jobs
      Runtime.current.pending_jobs
    end
  end
end
