# frozen_string_literal: true

require "securerandom"

module Proven
  # Runs the blocks of one proof against the real app: setup, actions, and checks.
  # Every block runs the way Rails runs the body of a test - wrapped the same way,
  # on a fresh instance of the proof class - but with its own real commits.
  #
  # It also keeps the part of the world that does not live in the database or on
  # the clock, the "scene": what a Rails test would carry from one line to the
  # next on its own instance and in its process. That is the jobs the app has put
  # on its queue, the proof's instance variables, its browser (the cookies and
  # settings of its integration session), and the locale and time zone in force.
  class Runtime
    # Where +thread+ was begun ("/app/config/initializers/worker.rb:3"), as Ruby
    # tells it; nil for the first thread of a process. (A thread's name may have
    # blanks in it: "AR Pool Reaper".)
    def self.birthplace(thread)
      thread.inspect[/ (\S+:\d+) [\w ]+>\z/, 1]
    end

    # Threads that libraries keep for housekeeping of their own, which nothing
    # the app does hangs on: Active Record's pool reaper, the thread behind
    # Timeout.
    HOUSEKEEPING = /\A(?:AR Pool Reaper|Timeout stdlib thread)\z/

    # The threads that are alive in this process besides the one that asks (and
    # Proven's own): [ours, others]. +ours+ are the places where the app's own code
    # - a file under +root+ (not a gem), a proof file - began one, or is running on
    # one right now.
    # +others+ are the rest, by name or birthplace, without the housekeeping ones.
    #
    # Asked once the app has booted. Every process Proven judges in is forked from
    # the one that booted the app, and a forked process has none of these threads:
    # whatever they do in the real app is not done there.
    def self.strangers(root)
      root = "#{root}/"
      vendor = "#{root}vendor/"
      ours = lambda do |place|
        place && ((place.start_with?(root) && !place.start_with?(vendor)) || Proven.proof_file?(place[/\A(.+?):\d+/, 1]))
      end
      mine = []
      others = []
      Thread.list.each do |thread|
        next if thread == Thread.current || thread.name.to_s.start_with?("proven")

        born = birthplace(thread)
        place = ours.call(born) ? born : thread.backtrace&.find(&ours)&.[](/\A.+?:\d+/)
        if place then mine << place.delete_prefix(root)
        elsif !thread.name.to_s.match?(HOUSEKEEPING) then others << (thread.name || born || thread.inspect).to_s
        end
      end
      [mine.uniq, others.uniq]
    end

    # Runs the block and adds to +places+ where a Ractor was started meanwhile
    # ("/app/config/initializers/noise.rb:1"), by whomever. Asked while the app
    # boots and while a proof file is read: what a Ractor reads of the clock is
    # the machine's, what it draws at random is heard by nobody (see Doors), and
    # one that lives on is not there in the processes forked later.
    def self.ractors_started(places)
      trace = TracePoint.new(:call) do
        frame = caller_locations(2, 1)&.first
        places << "#{frame&.absolute_path || frame&.path}:#{frame&.lineno}"
      end
      begin
        trace.enable(target: Ractor.method(:new))
      rescue ArgumentError
        trace = nil
      end
      yield
    ensure
      trace&.disable
    end

    # A step the developer declared: an action with one choice of arguments.
    Step = Struct.new(:action, :args) do
      def to_s
        "#{action}(#{args.map { |name, value| "#{name}: #{Values.show(value)}" }.join(", ")})"
      end

      def label
        action
      end

      def recipe
        recipe = { "action" => action.to_s, "args" => args.transform_keys(&:to_s) }
        recipe["stood"] = stood if stood
        recipe
      end

      # Tells two steps apart exactly (an argument 0.0 is not an argument -0.0).
      def key
        Values.exact([action, args.to_a])
      end

      # The random bytes the step was given when the search took it, for a proof
      # that has them kept (see Tokens): no part of what the step is, and given
      # to it again whenever it is taken again.
      attr_accessor :drawn

      # For a step of another run as this run has it (see Runtime#step_as_here):
      # where the values it is given here stood in this run's rows, by the name
      # of the argument - { "token" => { "table" => "share_links", "rowid" => 1,
      # "column" => "token" } }. nil for a step that is given what it was given.
      attr_accessor :stood
    end

    # A step nobody declared but the app set in motion: a worker picks up one of
    # the waiting jobs and runs it. +job+ is the job without its random id; +key+
    # says which of the waiting jobs it is, by what the job is and by where its
    # times stand among the times of the state it waits in (see Timeline).
    # +place+: where the job stood among the waiting jobs that were the same but
    # for their times (see #counterpart).
    JobStep = Struct.new(:job, :key, :place) do
      def to_s
        "(작업) #{Runtime.show_job(job)}"
      end

      def label
        :"(작업) #{job["job_class"]}"
      end

      def recipe
        recipe = { "job" => job["job_class"], "arguments" => job["arguments"], "scheduled_at" => job["scheduled_at"] }
        recipe["stood"] = stood if stood
        recipe
      end

      # (See Step#drawn.)
      attr_accessor :drawn

      # For a job of another run as this run has it (see Runtime#step_as_here):
      # where the values it was given that are drawn anew in every run stand in
      # this run's rows, by the value - { "Xy7...": { "table" => "share_links",
      # "rowid" => 1, "column" => "token" } }. nil for a job that is given what it
      # was given there.
      attr_accessor :stood
    end

    # A job waiting on the queue. +shape+ is everything about it except the ids that
    # are drawn at random; two jobs of the same shape are interchangeable. +entry+
    # (kept as Marshal wrote it - it names the job's class, and a process that
    # only passes the job on must not load that class by reading it: see unpack)
    # is the job as Rails' test adapter keeps it. +profile+ is the shape with its
    # times taken out (see Timeline).
    Waiting = Struct.new(:shape, :entry, :profile)

    # See the class comment. A scene is never changed once made.
    Scene = Struct.new(:jobs, :variables, :browser, :ambient)

    # What lasts from one request to the next in an integration session. +key+
    # tells two browsers apart by what the app would see in them; +shown+ is the
    # same for a person to read. +tokens+ are the values Rails drew at random and
    # keeps in the session (see DRAWN): the key leaves them out, but a browser
    # only stays the one it was while they stay the ones they were. +meanings+ is
    # what the key is made of: [name, attributes, what the app reads] of each cookie.
    Browser = Struct.new(:settings, :cookies, :key, :shown, :tokens, :meanings)

    # How one step ended:
    #   :ok       the block ran to its end
    #   :failed   an assertion inside the action did not hold
    #   :raised   any other exception got out
    #   :missing  the step could not be taken at all (the job is not on the queue,
    #             or a record it was to be given does not exist)
    # After :failed and :raised the block was cut short, so the state it left
    # behind is not a state the app was shown to reach on its own.
    #
    # +seen+ is what the block was answered by the app on the way: for every
    # request it made, the status and where it was sent on to. Two runs of a step
    # that got different answers were not the same run, even if both ran to their
    # end and left the same state behind.
    #
    # +held+: what each step property said about the step, if it ran to its end:
    # [number, status, message, location]. Their answers are part of what a step
    # did, like the answers to its requests.
    #
    # +seeds+: the seeds the app's code gave to generators it made on the way,
    # with where (see Chance.seeds). Two runs of a step that seeded a generator
    # differently were not the same run either: the numbers it then gave may
    # have decided nothing this time, and something the next.
    #
    # +own+: true for a step that ended in an exception of the proof's own making
    # - a name the proof does not know - which says nothing about the app.
    #
    # +drawn+: the random bytes the step was given, where the proof has them kept
    # (see Tokens). Not part of how the step ended: a run with other bytes that
    # ends the same way is the same run.
    Outcome = Struct.new(:kind, :error, :message, :location, :assertions, :seen, :held, :seeds, :own, :drawn) do
      # (A time in a message is told to the second: the fraction below it only
      # says how often the clock had been read by then.)
      def signature
        [kind, error, message&.gsub(/(\d\d:\d\d:\d\d)\.\d+/, "\\1"), assertions, seen, seeds, held&.map { |answer| answer.first(2) }]
      end

      # What the app did, without what the step properties said about it.
      def doing
        signature[0...-1]
      end

      # The signature of a run of the same step at other times: a time in a
      # message is not told at all.
      # (A seed is a number that is made something of, not a time that is only
      # earlier or later than another: it is told as it is.)
      def timeless
        [kind, error, Timeline.timeless(message), assertions, seen, seeds, held&.map { |answer| answer.first(2) }]
      end

      def completed?
        kind == :ok
      end
    end

    # A check block's answer. status is :true, :false, or :error (no answer).
    Check = Struct.new(:status, :message, :location)

    # What a step property read in one state: the value, or why there is none.
    Sight = Struct.new(:value, :refusal)

    # Raised inside a look-only block when it has no answer to give, with the
    # reason. (Not one of Proven's own errors: those end the whole run.)
    class Unanswerable < StandardError; end

    # Raised when a block that may only look reaches for the list of sent mail.
    # Not a StandardError, so that no rescue in the app takes it for its own.
    class Peeked < Exception; end # rubocop:disable Lint/InheritException

    # Stands where the list of sent mail is while a block that may only look runs.
    # Sent mail is not part of any state, so there is nothing true to show.
    class Outbox < BasicObject
      def initialize(runtime)
        @runtime = runtime
      end

      def method_missing(name, *)
        @runtime.peeked(
          "보낸 메일을 보거나 메일을 보내려 했습니다(deliveries.#{name}). 보낸 메일은 상태가 아니어서 확인 블록에서는 볼 수 없습니다. " \
          "메일은 보내는 행동 안에서 단언하세요"
        )
      end

      %i[== != ! equal? instance_eval instance_exec].each do |name|
        define_method(name) { |*| method_missing(name) }
      end
    end

    RANDOM_JOB_KEYS = %w[job_id provider_job_id].freeze
    # What the parts of a waiting job are called when one of them is pointed at.
    JOB_FIELDS = {
      "scheduled_at" => "예약 시각(scheduled_at)", "arguments" => "인자", "executions" => "실행한 횟수(executions)",
      "exception_executions" => "예외별로 실행한 횟수(exception_executions)", "queue_name" => "큐 이름",
      "priority" => "우선순위", "enqueued_at" => "큐에 넣은 시각(enqueued_at)", "locale" => "로캘", "timezone" => "시간대"
    }.freeze
    # Words on a line of a proof that reach for the answer to a request.
    # (Not a method called on something else: document.response is the app's own.)
    # Frames of Rails' assertions, as a backtrace writes them (Ruby 3.3: in
    # `assert_nothing_raised'; from 3.4 on: in 'ActiveSupport::Testing::Assertions#assert_nothing_raised').
    NOTHING_RAISED = %r{/active_support/testing/assertions\.rb:\d+:in [`'](?:[\w:]+[#.])?assert_nothing_raised'}
    OR_WARN = %r{/active_support/testing/assertions\.rb:\d+:in [`'](?:[\w:]+[#.])?_assert_nothing_raised_or_warn'}

    ANSWER = /(?<![.\w@:])response\b|\bassert_select\b|\bassert_dom\b|\bcss_select\b|\bhtml_document\b|(?<![.\w@:])parsed_body\b/

    # SQL that asks the database for a random value, and SQL that makes storage
    # belonging to one connection only. Neither can be followed.
    CHANCE = Store::Sqlite::CHANCE
    ELSEWHERE = /\A\s*ATTACH\b|\bCREATE\s+TEMP(?:ORARY)?\b/i
    # A date function of SQLite. Given the word 'now' (or 'subsec' alone) as a bound
    # value, it reads the database's clock just as it does when the word is in the text.
    TIME_FUNCTION = Store::Sqlite::TIME_FUNCTION
    CLOCK_WORD = /\A\s*(?:now|subsec|subsecond)\s*\z/i
    CACHE = /\Acache_(?:write|write_multi|delete|delete_multi|delete_matched|increment|decrement|clear|cleanup|prune|read|read_multi|fetch_hit|exist\?)\.active_support\z/
    NOTHING = [].freeze

    class << self
      attr_accessor :current

      def show_job(job)
        arguments = Array(job["arguments"]).map { |argument| Values.show_job_argument(argument) }.join(", ")
        "#{job["job_class"]}(#{arguments})"
      end

      # exit, a failed require, endless recursion: each ends a block as surely as any
      # exception, and none of them may end Proven. Signals and Proven's own errors may.
      def passes_through?(error)
        error.is_a?(SignalException) || error.is_a?(NoMemoryError) || error.is_a?(Proven::Error)
      end
    end

    # +unseen+: what the app did that Proven cannot follow, with what shows it
    # ({ database_clock: ["SELECT ..."], ... }).
    attr_reader :proof, :clock, :unexplorable_jobs, :unseen, :busy_since, :busy_with, :cache_users

    # The smallest fraction of a second (in microseconds) met in any state that
    # somebody wrote down, rather than the clock; nil if there was none.
    attr_reader :least_written

    # Microseconds that pass before every step, as if the one who takes it had
    # waited that long. Anything but 0 is for finding out whether the app makes
    # something of how soon one step follows another (see Explorer#keep_pace).
    attr_accessor :gap

    # Whole seconds that pass before every step, in the same way. Anything but 0
    # is for finding out whether the app does something else when its steps do
    # not all fall into one second (see Explorer#audit_seconds).
    attr_accessor :wait

    def initialize(proof, database:, clock:)
      @proof = proof
      @definition = proof.definition
      @database = database
      @clock = clock
      @waiting = []
      @variables = {}.freeze
      @browser = nil
      @ambient = nil
      @queues = []
      @noted = []
      @meanings = {}
      @expected = []
      @unexplorable_jobs = Hash.new(0)
      @unseen = {}
      # The first statement that handed the word 'now' to SQL as a value (see watching).
      @clock_word = nil
      @cache_users = []
      @failures = [Minitest::Assertion]
      @failures << RSpec::Expectations::ExpectationNotMetError if defined?(RSpec::Expectations::ExpectationNotMetError)
      # Step properties, each with its number (see Explorer#properties).
      @across = @definition.properties.each_with_index.select { |property, _| property.kind == :step }
      @last_sights = nil
      @gap = 0
      @wait = 0
      # How many constants the app's autoloaders have loaded in this process since
      # this was set up (a process started later counts on from its parent's number).
      @autoloads = 0
      Rails.autoloaders.each { |loader| loader.on_load { @autoloads += 1 } } if defined?(Rails.autoloaders)
    end

    # Empties the database and the scene, sets the clock, and runs the setup blocks.
    def start(instant)
      @database.restore(@database.empty)
      @clock.set(instant)
      @waiting = []
      @variables = {}.freeze
      @browser = nil
      self.ambient = @home
      instance = @proof.new
      @drawing = [@other_script || (@fresh_tokens ? nil : @setup_script)] if @definition.tokens
      unit("setup") do
        @definition.setups.each { |block| instance.instance_exec(&block) }
        refuse_leftovers(instance)
      end
      # (What setup was given the first time, it is given every time after.)
      @setup_script ||= @drawn if @definition.tokens && !@fresh_tokens
      raise @noted.first if @noted.any? # an assertion failed in setup and was swallowed

      @waiting = @arrived
      keep(instance, "setup")
    ensure
      @drawing = nil
      @taken_stock = false
    end

    # For a proof that has its random bytes kept (see Tokens): +setup_script+ is
    # what setup was given when the world was first begun, and is given again;
    # with +fresh_tokens+ nothing is given again - setup and every step draw their
    # bytes anew, as the app does. +other_script+, where it is set, is what setup
    # or a step is given instead of either: some of the bytes the search gave it,
    # so that the rest are drawn anew (see Explorer#audit_asks).
    attr_accessor :setup_script, :fresh_tokens, :other_script

    # What setup, or the step that was taken last, was handed (see Tokens.finish).
    attr_reader :drawn

    # A state laid out for telling where two of them differ (see
    # Explorer#audit_asks, Tokens.regions): the rows, the proof's variables, the
    # browser and the waiting jobs - the parts apart_from_tokens holds against
    # each other, in that order (LAID_OUT) - with the fractions of their times
    # left out.
    def laid_out(snapshot, scene)
      Timeline.strip([
        snapshot.images.map { |image| [image.tables.to_a, image.sequences, image.header] },
        scene.variables.to_a,
        scene.browser && [scene.browser.settings, scene.browser.meanings],
        scene.jobs.map(&:shape)
      ], [])
    end

    LAID_OUT = %i[rows variables browser jobs].freeze

    # ---- the scene ---------------------------------------------------------------

    def scene
      Scene.new(@waiting.dup.freeze, @variables, @browser, @ambient)
    end

    # (The rows and the clock are put back by the caller, before this.)
    def scene=(scene)
      @waiting = scene.jobs.dup
      @variables = scene.variables
      @browser = scene.browser
      @ambient = scene.ambient
      @taken_stock = @clock.settled?
    end

    # What makes two states the same state: every row of every table, the id
    # counters, the second the clock stands at, and the scene (the jobs waiting on
    # the queue - which ones, not in which order they came - the proof's own
    # variables, its browser, the locale and time zone in force). Times count by
    # their second and by the order they come in (see Timeline).
    #
    # +snapshot+ is the rows as they are now. Working out the key takes stock of
    # the state: which of its times are the clock's is settled here (see Clock#own?).
    def state_key(snapshot)
      marks, own = chronology(snapshot)
      snapshot.images.each do |image|
        image.profiles.each do |table, profile|
          @unseen[:time_ties] ||= ["#{table}.#{profile.tie[0]}", profile.tie[1].to_s] if profile.tie
        end
      end
      key = [
        @clock.base,
        snapshot.images.map do |image|
          [image.profiles.values.map { |profile| Timeline.key(profile, marks) }, image.sequences, image.header]
        end,
        @waiting.map { |job| Values.exact(Timeline.key(job.profile, marks)) }.sort,
        Timeline.key(variables_profile, marks),
        Timeline.key(browser_profile, marks),
        @ambient
      ]
      @clock.settle(own)
      @taken_stock = true
      key
    end

    # Where the proof's variables stand in a state key.
    VARIABLES = 3
    # Among the variables of a scene: which places hold one and the same object
    # (see Values.aliases). No variable has this name.
    SAME = :"(같은 객체)"

    # Is the state the world is in now (its key is +key+) the state of the search
    # with the key +expected+ and the scene +scene+ - when the clock keeps another
    # pace than it did in the search? It is if the keys are the same, or differ only
    # in digests held by the proof's variables that stand in for the search's
    # (see Timeline.alike? and +pairs+ there).
    def same_state?(key, expected, scene, pairs)
      return key == expected unless scene && key.size == expected.size
      return false unless key.each_index.all? { |index| index == VARIABLES || key[index] == expected[index] }
      return false unless Array(key[VARIABLES]).drop(1) == Array(expected[VARIABLES]).drop(1)

      Timeline.alike?(Timeline.strip(scene.variables.to_a, []), Timeline.strip(@variables.to_a, []), pairs)
    end

    # Is the world as it is now (+snapshot+ holds its rows) the state of the search
    # with the rows +theirs+ and the scene +scene+, but for when things happened?
    # The times are left out altogether - which second each lies in, too - and
    # everything else has to be the same: every other value of every row, the id
    # counters, the jobs and what they were given, the proof's variables (but for
    # digests that stand in for one another, see #same_state?), the browser.
    def same_but_for_times?(snapshot, theirs, scene, pairs)
      rows = ->(shot) { Timeline.timeless(shot.images.map { |image| [image.tables.to_a, image.sequences, image.header] }) }
      jobs = ->(waiting) { waiting.map { |job| Values.exact(Timeline.timeless(job.shape)) }.sort }
      rows.call(snapshot) == rows.call(theirs) && jobs.call(@waiting) == jobs.call(scene.jobs) &&
        Timeline.alike?(Timeline.timeless(scene.variables.to_a), Timeline.timeless(@variables.to_a), pairs) &&
        browser_but_for_times(scene.browser) == browser_but_for_times(@browser) && scene.ambient == @ambient
    end

    # What tells +browser+ apart from another one, with every time taken out of it:
    # the time each cookie runs out at (a cookie that is good for half an hour
    # runs out a second later when it is set a second later) and the times in
    # what the cookies say. That a cookie runs out at all, and that it has by
    # now, stays.
    def browser_but_for_times(browser)
      return nil unless browser

      Values.exact([browser.settings, browser.meanings.map do |name, attributes, meant|
        [name, attributes.to_h { |key, value| [key, COOKIE_TIMES.include?(key.to_s.downcase) ? Timeline::MARK : value] }, Timeline.timeless(meant)]
      end])
    end

    COOKIE_TIMES = %w[expires max-age].freeze

    # Where the world as it is now (+snapshot+ holds its rows) is not the state of
    # the search with the rows +theirs+ and the scene +scene+ - leaving aside the
    # values made of random bytes, which are other ones here (see Tokens.unlike):
    # [why, which part, where in it, their value, our value], or nil if it is
    # that state but for those. +pairs+ keeps which value stands for which.
    #
    # Times count as they do in the key of a state: by their second, and by the
    # order their fractions come in (the times of the waiting jobs by their
    # second alone).
    #
    # +cells+, if given, is told every such value in the rows, the proof's
    # variables and the browser: [[database, table, column], theirs, ours, which
    # part, where in it] - the two whole values, as they stand there (the column
    # is nil for what is not in the rows).
    #
    # +timeless+: the world was come to at other times than the search's state
    # (seconds were let pass on the way - see Explorer#audit_stamps). Then the
    # times are not held against each other at all: what is compared is what is
    # left when they are taken out (Timeline.timeless), as in same_but_for_times?.
    def apart_from_tokens(snapshot, theirs, scene, pairs, cells = nil, timeless: false)
      rows = ->(shot) { shot.images.map { |image| [image.tables.to_a, image.sequences, image.header] } }
      browser = ->(one) { one && [one.settings, one.meanings] }
      once = []
      again = []
      return apart_but_for_times(rows.call(theirs), rows.call(snapshot), scene, pairs, cells) if timeless

      [
        [:rows, rows.call(theirs), rows.call(snapshot)],
        [:variables, scene.variables.to_a, @variables.to_a],
        [:browser, browser.call(scene.browser), browser.call(@browser)],
        [:ambient, scene.ambient, @ambient]
      ].each do |part, one, other|
        passed = cells && part != :ambient ? [] : nil
        trouble = Tokens.unlike(Timeline.strip(one, once), Timeline.strip(other, again), pairs, [], passed)
        return [trouble[0], part, *trouble.drop(1)] if trouble

        # (Where a value stands in the rows: database, 0, table, 1, row, cell.)
        passed&.each do |where, one_value, other_value|
          column = part == :rows && where.size == 6 && where[1].zero? && where[3] == 1 ? [where[0], where[2], where[5]] : nil
          cells << [column, one_value, other_value, part, where]
        end
      end
      shapes = ->(jobs) { jobs.map { |job| Timeline.strip(job.shape, []) } }
      trouble = Tokens.unlike_in_any_order(shapes.call(scene.jobs), shapes.call(@waiting), pairs)
      return [trouble[0], :jobs, *trouble.drop(1)] if trouble

      order = lambda do |fractions|
        ranks = fractions.uniq.sort.each_with_index.to_h
        fractions.map { |fraction| ranks.fetch(fraction) }
      end
      order.call(once) == order.call(again) ? nil : [:order, :times, [], nil, nil]
    end

    # (see apart_from_tokens: the same, with every time taken out.)
    def apart_but_for_times(their_rows, our_rows, scene, pairs, cells)
      browser = lambda do |one|
        one && [one.settings, one.meanings.map do |name, attributes, meant|
          [name, attributes.to_h { |key, value| [key, COOKIE_TIMES.include?(key.to_s.downcase) ? Timeline::MARK : value] }, meant]
        end]
      end
      [
        [:rows, their_rows, our_rows],
        [:variables, scene.variables.to_a, @variables.to_a],
        [:browser, browser.call(scene.browser), browser.call(@browser)],
        [:ambient, scene.ambient, @ambient]
      ].each do |part, one, other|
        passed = cells && part != :ambient ? [] : nil
        trouble = Tokens.unlike(Timeline.timeless(one), Timeline.timeless(other), pairs, [], passed)
        return [trouble[0], part, *trouble.drop(1)] if trouble

        passed&.each do |where, one_value, other_value|
          column = part == :rows && where.size == 6 && where[1].zero? && where[3] == 1 ? [where[0], where[2], where[5]] : nil
          cells << [column, one_value, other_value, part, where]
        end
      end
      shapes = ->(jobs) { jobs.map { |job| Timeline.timeless(job.shape) } }
      trouble = Tokens.unlike_in_any_order(shapes.call(scene.jobs), shapes.call(@waiting), pairs)
      trouble && [trouble[0], :jobs, *trouble.drop(1)]
    end

    # (in words) The place apart_from_tokens told of: +part+ of the state, and
    # +where+ in it. +snapshot+: rows of the same tables, for their names.
    def token_place(part, where, snapshot = nil)
      case part
      when :rows
        image, kind, table, _, row, cell = where
        return "데이터베이스" unless image && snapshot
        return kind == 1 ? "다음 id" : "데이터베이스의 #{Database::HEADER.join(", ")}" unless kind&.zero?

        name, rows = snapshot.images[image].tables.to_a[table.to_i]
        return "#{name} 표" unless row && rows && rows[row]

        column = cell.to_i.positive? && @database.stores[image].tables.find { |known| known.name == name }&.columns&.at(cell - 1)
        "#{name}##{rows[row].first}#{"의 #{column}" if column}"
      when :variables then (name = @variables.to_a.dig(where.to_a.first.to_i, 0)) ? "증명의 변수 #{name}" : "증명의 변수"
      when :browser then "브라우저(쿠키·세션)"
      when :jobs then "큐에서 기다리는 작업"
      when :ambient then "I18n.locale·Time.zone"
      else ""
      end
    rescue StandardError
      ""
    end

    # The state with every time the clock gave out cut down to its second. States
    # that differ in nothing but the order those times come in have the same shape.
    def shape_key(snapshot)
      marks, = chronology(snapshot)
      shape = lambda do |profile|
        [profile.skeleton, profile.fractions.map { |fraction| marks.fetch(fraction).last }]
      end
      [
        @clock.base,
        snapshot.images.map { |image| [image.profiles.values.map(&shape), image.sequences, image.header] },
        @waiting.map { |job| Values.exact(shape.call(job.profile)) }.sort,
        shape.call(variables_profile),
        shape.call(browser_profile),
        @ambient
      ].hash
    end

    # Where the scene +actual+ is not the scene +expected+, in a few words for a
    # person, as Database#difference does it for rows: the jobs waiting, the
    # proof's variables, its browser, the locale and time zone in force.
    #
    # +timeless+: times are not what is being compared (see Explorer#walk).
    SIGNED_TOKEN = "(Rails가 서명한 토큰이 들어 있습니다 - generate_token_for, signed_id(expires_in:). 만료 시각이 밀리초까지 들어 있어서, 같은 " \
      "밀리초에 만든 두 토큰은 글자까지 같고 그렇지 않으면 다릅니다. 탐색의 시계에서는 같은 초에 만든 토큰이 모두 같은 글자였습니다. 증명에서 " \
      "토큰을 한 번만 만들면(예: @token ||= ...) 판정할 수 있습니다)"

    # Does +value+ (as a scene keeps it) hold a message Rails has signed?
    def signed?(value)
      case value
      when String then Timeline::SIGNED.match?(value)
      when Array then value.any? { |item| signed?(item) }
      when Hash then value.any? { |key, item| signed?(key) || signed?(item) }
      else false
      end
    end

    def scene_difference(expected, actual, timeless: false)
      places = []
      bare = ->(value) { timeless ? Timeline.timeless(value) : value }
      once = expected.jobs.map(&:shape)
      again = actual.jobs.map(&:shape)
      once.reject! { |shape| (index = again.index { |other| bare.call(other) == bare.call(shape) }) && again.delete_at(index) }
      once.each do |shape|
        index = again.index do |other|
          other["job_class"] == shape["job_class"] && bare.call(other["arguments"]) == bare.call(shape["arguments"])
        end
        other = index && again.delete_at(index)
        fields = other && (shape.keys | other.keys).reject do |field|
          same_moment?(shape[field], other[field]) || (timeless && bare.call(shape[field]) == bare.call(other[field]))
        end
        next if fields && fields.empty?

        places << "큐에서 기다리는 작업 #{Runtime.show_job(shape)}" +
          (fields ? "의 #{fields.map { |field| JOB_FIELDS.fetch(field, field) }.join(", ")}#{jitter(shape, fields)}" : "(한 번은 있고 한 번은 없음)")
      end
      again.each { |shape| places << "큐에서 기다리는 작업 #{Runtime.show_job(shape)}(한 번은 있고 한 번은 없음)" }

      (expected.variables.keys | actual.variables.keys).each do |name|
        next if Values.exact(bare.call(expected.variables[name])) == Values.exact(bare.call(actual.variables[name]))

        places << "증명의 변수 #{name}#{SIGNED_TOKEN if [expected, actual].any? { |scene| signed?(scene.variables[name]) }}"
      end

      one = expected.browser&.shown || {}
      other = actual.browser&.shown || {}
      names = (one.keys | other.keys).reject { |name| one[name] == other[name] }
      if names.any? then places << "브라우저(#{names.join(", ")})"
      elsif timeless ? browser_but_for_times(expected.browser) != browser_but_for_times(actual.browser) : expected.browser&.key != actual.browser&.key
        # (What the cookies say is the same: what they are sent with is not.)
        places << "브라우저의 쿠키에 딸린 것(#{timeless ? "만료 시각 말고 " : "만료 시각, "}경로, 도메인, secure 같은 속성)"
      end

      ["I18n.locale", "Time.zone"].each_with_index do |name, position|
        places << name unless expected.ambient&.at(position) == actual.ambient&.at(position)
      end
      places
    end

    # A word of help with an error whose cause someone who writes Rails tests, but
    # has not written a proof before, would not guess. "" for every other error.
    # It is only ever added to what the error itself says.
    def hint(error)
      return "" unless error.is_a?(NameError)

      receiver =
        begin
          error.receiver
        rescue ArgumentError
          return ""
        end
      if receiver.is_a?(Proof)
        helper_hint(error.name)
      elsif receiver.nil? && error.is_a?(NoMethodError) && @observed && @observed.empty? && written(error).to_s.match?(ANSWER)
        " (이 블록에서는 요청을 보내지 않아서 response가 nil입니다. 응답은 요청을 보낸 그 블록 안에서만 볼 수 있습니다: 다음 블록으로 이어지는 것은 " \
          "쿠키와 세션, 인스턴스 변수입니다. 응답에 대한 단언은 요청을 보내는 행동 안에 적으세요)"
      else
        ""
      end
    rescue StandardError
      ""
    end

    # The class names of the jobs waiting right now, the running block's included.
    def pending_jobs
      @queues.flat_map { |queue| queue.enqueued_jobs.map { |entry| entry["job_class"] } }
    end

    # ---- taking steps ------------------------------------------------------------

    # Every step that can be taken from the current state: each action with each
    # choice of arguments, and each waiting job.
    #
    # +only+: the name of an action - then only the steps of that action.
    def steps(only: nil)
      instance = context
      declared, disturbed = look("행동의 인자 고르기", instance) do
        @definition.actions.flat_map do |action|
          next [] if only && action.name != only

          combinations = action.domains.reduce([{}]) do |chosen, (name, domain)|
            chosen.flat_map { |bound| domain.values(instance, bound).map { |value| bound.merge(name => value) } }
          end
          combinations.map { |args| Step.new(action.name, args) }
        end
      end
      raise DefinitionError, "행동의 인자를 고르는 블록은 읽기만 해야 하는데 #{disturbed}." if disturbed
      return declared if only

      places = Hash.new(0)
      declared + waiting_keys.uniq(&:last).map do |job, key|
        form = job_form(job.shape)
        JobStep.new(job.shape, key, (places[form] += 1) - 1)
      end
    end

    # The job step that stands, in the state the world is in, where +step+ stood
    # in the run that listed it. A run that is made again may begin at another
    # time, or with other pauses between its steps, so the times in the job's
    # data - and with them its key - may be other ones here: it is the job at the
    # same place (+place+) among the waiting jobs that are the same but for their
    # times. Any other step is itself.
    def counterpart(step)
      return step unless step.is_a?(JobStep) && step.place

      wanted = job_form(step.job)
      job, key = waiting_keys.uniq(&:last).select { |waiting, _| job_form(waiting.shape) == wanted }[step.place]
      return step unless job

      here = JobStep.new(job.shape, key, step.place)
      here.drawn = step.drawn
      here
    end

    # +encoded+ (what a step is given) with the id of every record in it in the
    # form the record's table keeps it in (see kept_id). Two runs of a world have
    # in common what stands in their rows: a record that two steps are given is
    # the same record if the two ids are kept as the values that stand for each
    # other there - whatever the model makes of them when it hands them out.
    def as_kept(encoded)
      case encoded
      when Array then encoded.map { |item| as_kept(item) }
      when Hash
        if encoded.key?("record") then encoded.merge("id" => kept_id(encoded))
        elsif encoded.key?("hash") then { "hash" => encoded["hash"].map { |key, item| [as_kept(key), as_kept(item)] } }
        else encoded
        end
      else encoded
      end
    end

    # The id of a record (+encoded+: what a step is given for the record) as its
    # table keeps it, where the model keeps its ids in another form than it hands
    # them out in - sixteen bytes for a UUID that it writes as twenty-five
    # letters: the model's own type for its key says what is kept for an id.
    # The id itself otherwise.
    def kept_id(encoded)
      id = encoded["id"]
      return id unless id.is_a?(String)

      model = encoded["record"].safe_constantize
      key = model&.primary_key
      return id unless key.is_a?(String)

      kept = model.type_for_attribute(key).serialize(id)
      kept = kept.to_s if defined?(ActiveModel::Type::Binary::Data) && kept.is_a?(ActiveModel::Type::Binary::Data)
      kept.instance_of?(String) ? kept : id
    rescue ::StandardError
      id
    end

    # What a job is but for its times.
    def job_form(shape)
      Values.exact(Timeline.timeless(["job", shape]))
    end

    # The world as it is now, for whoever lists steps in it and has another run
    # take them (see #step_as_here): its rows, its scene, the second the clock
    # stands at.
    def world
      [@database.snapshot, scene, @clock.base]
    end

    # The step +step+ of another run, as this run has it - or nil, if this run is
    # not known to have that step. +world+ is the world the other run listed the
    # step in (see #world; nil: not known).
    #
    # What a list in the proof gives a step is there in every world. What a
    # model, a scope or a block chose for it was chosen from the world as it was
    # then - and by the process that chose: a block may go by something that
    # process keeps. So the world this run has come to is asked whether it offers
    # the step here (see #offered?), after the step has been given, for every
    # value that is drawn anew in every run (a token, the id of a record whose ids
    # are drawn at random), the value that stands here where that one stood there:
    # in the same column of the same row, if what stands there now differs from
    # it as one such value differs from another (see Tokens.unlike).
    #
    # +trusted+: the run that listed the step was a run like this one - a process
    # of its own that took the same steps from an empty database, and listed at
    # the end. If this run has come to that very state (by what makes two states
    # one state: see #state_key), it is where that one was, and is not asked. (A
    # step the search listed is never taken on trust: the search's process has
    # been down every other branch as well, and what it keeps of them is not in
    # any state.)
    #
    # A waiting job is a step wherever it waits. One that was given such a value
    # is, here, the job that was given the value standing in its place.
    def step_as_here(step, world, trusted: false)
      step = counterpart(step)
      if step.is_a?(JobStep)
        return world ? job_as_here(step, world[0], world[1]) : step
      end

      chosen = @definition.action(step.action).domains.select { |_, domain| domain.chosen? }.keys
      return step if chosen.empty?
      return (trusted || offered?(step) ? step : nil) unless world

      rows, scene, second = world
      now = @database.snapshot
      that = that_state?(now, rows, scene, second)
      return step if that && trusted

      stood = {}
      args = step.args.to_h do |name, encoded|
        [name, !that && chosen.include?(name) ? standing(encoded, rows, now) { |place| stood[name.to_s] ||= place } : encoded]
      end
      here = step
      unless stood.empty?
        # (What the report says of a record: where its id stands in its own table,
        # rather than the first place the id happens to stand at - a row of
        # another table that points at the record.)
        args.each do |name, encoded|
          next unless stood.key?(name.to_s) && encoded.is_a?(Hash) && encoded.key?("record")

          own = own_place(encoded["record"], kept_id(encoded), now) and stood[name.to_s] = own
        end
        here = Step.new(step.action, args.freeze)
        here.stood = stood.freeze
        here.drawn = step.drawn
      end
      offered?(here) ? here : nil
    end

    # What stands in the rows +rows+ at +place+ ({ "table" =>, "rowid" =>, "column" => }); nil if there is no such row.
    def cell_at(rows, place)
      rows.images.each_with_index do |image, index|
        lines = image.tables[place["table"]] or next
        cell = @database.stores[index].tables.find { |known| known.name == place["table"] }&.columns&.index { |column| column.to_s == place["column"] } or next
        line = lines.find { |row| row.first == place["rowid"] } or return nil
        return line[cell + 1]
      end
      nil
    end

    # Where the id +kept+ (as the table keeps it) of a record of the class named
    # +model_name+ stands in the record's own table, in the rows +rows+:
    # { "table" =>, "rowid" =>, "column" => }, or nil if it does not stand there.
    def own_place(model_name, kept, rows)
      model = model_name.to_s.safe_constantize
      key = model&.primary_key
      return unless key.is_a?(String) && kept.instance_of?(String)

      table = model.table_name
      rows.images.each_with_index do |image, index|
        lines = image.tables[table] or next
        cell = @database.stores[index].tables.find { |known| known.name == table }&.columns&.index { |column| column.to_s == key } or next
        line = lines.find { |row| row[cell + 1] == kept } or next
        return { "table" => table, "rowid" => line.first, "column" => key }
      end
      nil
    rescue ::StandardError
      nil
    end

    # Does the world, as this run has it now, offer the step +step+: is it among
    # what the proof's models, scopes and blocks choose for that action here?
    #
    # Asked in a process of its own, which is thrown away afterwards (see
    # Child.aside): choosing runs the proof's blocks and with them code of the
    # app, and this run is to be made of its steps and of nothing else. No answer
    # (the choosing was refused, or did not end) is a no.
    def offered?(step)
      key = step.key
      listed = Child.aside(database: @database, patience: @patience || PATIENCE) do
        steps(only: step.action).any? { |candidate| candidate.key == key }
      end
      listed == true
    end

    # How long a look aside may take (see #offered?), in seconds, unless told
    # otherwise: Explorer gives it the time the whole run may take.
    PATIENCE = 60.0
    attr_writer :patience

    # What a step of another run that this run does not have is said to have
    # ended with (see #replay).
    NOT_OFFERED = "이 실행이 온 세계에서는 이 걸음이 나오지 않습니다. 이 걸음의 인자는 모델·스코프·블록이 고르는 값인데, 여기서는 그 값을 고르지 않습니다"

    # Takes one step. With +fresh_job_id+, a job is run under a newly drawn id, so
    # that a job whose effect depends on its id shows up as unrepeatable.
    #
    # A proof with step properties has them look at the world before the step and
    # again after it, unless +weigh+ is false: a step that leads out of the proof's
    # bounds is not judged, and only the caller knows where it led (it then asks
    # with #compare, or not at all). +sights+ is what the properties saw before,
    # for a caller that has it already; otherwise they look now.
    def perform(step, fresh_job_id: false, sights: nil, weigh: true)
      take_stock
      @clock.skip(@gap) if @gap.positive?
      @clock.wait(@wait) if @wait.positive?
      weigh &&= @across.any?
      sights ||= self.sights if weigh
      @performing = step
      if @definition.tokens
        @drawn = nil
        @drawing = [@other_script || (@fresh_tokens ? nil : step.drawn)]
      end
      outcome = step.is_a?(JobStep) ? work(step, fresh_job_id) : act(step)
      @performing = nil
      if @definition.tokens
        outcome.drawn = @drawn || NOTHING
        # (The first time a step is taken is when the search takes it.)
        step.drawn ||= outcome.drawn unless @fresh_tokens || @other_script || step.frozen?
      end
      outcome.held = compare(sights) if weigh && outcome.completed?
      outcome
    ensure
      @performing = nil
      @drawing = nil
      @taken_stock = false
    end

    # What each step property reads in the state the world is in now, by number
    # (nil if the proof has none).
    def sights
      @across.to_h { |property, number| [number, sight(property)] } if @across.any?
    end

    # Asks every step property about the step just taken: +before+ is what each
    # read before it. Returns their answers as Outcome#held has them. What each
    # reads now is kept (#last_sights): the same as #sights would give here.
    def compare(before)
      @last_sights = {}
      @across.map do |property, number|
        check, @last_sights[number] = judge(property, before.fetch(number))
        [number, check.status, check.message, check.location]
      end
    end

    attr_reader :last_sights, :sights_before_last, :autoloads

    # (after #replay) What the step properties read before the last step and the
    # state they read it in - if reading it loaded code of the app, nil otherwise.
    #
    # A look is not nothing: a block that names a class has it loaded, and in the
    # test environment the app loads a class when it is first used. A step taken
    # after such a look was taken by a process that had more loaded than the app
    # would have had. The run is then made once more, by a process that does not
    # look and is told what this one saw (see #replay, Explorer#from_scratch).
    def looked
      [@sights_before_last, @key_before_last] if @look_loaded
    end

    # The state the world was in before the last step of #replay (where the proof
    # has step properties).
    attr_reader :key_before_last

    # Evaluates a check block (always / sometimes / bound). The block may only look:
    # if it writes, enqueues, moves the clock or changes the scene, there is no
    # answer. Its answer is true or false and nothing else - a truthy relation or
    # a count is no answer.
    def check(property)
      value, refusal = consult(property.description, property.block) { |instance| instance.instance_exec(&property.block) }
      return refusal if refusal

      case value
      when true then Check.new(:true)
      when false then Check.new(:false, "블록이 false를 돌려주었습니다")
      else Check.new(:error, not_an_answer(value), block_location(property.block))
      end
    end

    # Runs +path+ from an empty database, one step after another, with nothing
    # restored behind the app's back. This is what "reproduced" means.
    #
    # The step properties look at the world before the last step, unless +look+
    # is false (see #looked).
    #
    # +worlds+: the worlds the steps were listed in by the run that found them,
    # by their position (see #world), or nil where that is not known. A step
    # this run does not have (see #step_as_here) is not taken, and nothing after
    # it means anything.
    def replay(instant, path, look: true, worlds: nil)
      start(instant)
      rows = @database.snapshot
      around = scene
      @sights_before_last = @key_before_last = nil
      @look_loaded = false
      path.each_with_index.map do |step, position|
        # Whether the last step is to be judged depends on where it leads, which
        # the caller looks at (see Explorer#reproduce).
        if position == path.size - 1 && @across.any?
          @key_before_last = state_key(rows)
          if look
            loaded = @autoloads
            @sights_before_last = sights
            @look_loaded = @autoloads > loaded
          end
        end
        before = @clock.base
        here = step_as_here(step, worlds && worlds[position])
        outcome = here ? perform(here, weigh: false) : Outcome.new(:missing, nil, NOT_OFFERED, nil, 0)
        step = here || step
        now_rows = @database.snapshot
        now_around = scene
        changes = @database.changes(rows, now_rows) + scene_changes(around, now_around, step)
        rows = now_rows
        around = now_around
        Verdict::Step.new(step, outcome, changes, @clock.base - before)
      end
    end

    # Listens, for as long as the block runs, to what the app announces by itself
    # (Active Support notifications; nothing in the app is touched).
    #
    # Jobs. In the test environment Rails gives jobs to its test adapter, which
    # keeps them without running them. Those are taken from there after every
    # block and become part of the scene. A job handed to any other adapter is out
    # of reach (it ran at once, or went to a real queue), and is only counted.
    #
    # SQL. Some statements make the result depend on something Proven neither
    # holds still nor sees: the database's own clock, its random numbers, storage
    # that belongs to one connection, the order of rows that tie on a time.
    #
    # Cache. A value written to a real cache store stays there, outside every state.
    #
    # Each of these is remembered, and then no proof is claimed.
    def watch
      # (A process started by one that is watching already goes on being watched.)
      return yield if @watched

      @watched = true
      @home = ambient_now
      find_outbox

      subscribers = %w[enqueue.active_job enqueue_at.active_job enqueue_all.active_job].map do |event|
        ActiveSupport::Notifications.monotonic_subscribe(event) do |_name, _start, _finish, _id, payload|
          adapter = payload[:adapter]
          if test_queue?(adapter)
            @queues << adapter unless @queues.any? { |queue| queue.equal?(adapter) }
            (payload[:jobs] || [payload[:job]]).each do |job|
              @expected << job.job_id if job.respond_to?(:successfully_enqueued?) && job.successfully_enqueued?
            end
          else
            @unexplorable_jobs[adapter.class.name] += 1
          end
        end
      end
      clock_defaults = @database.clock_defaults
      chance_defaults = @database.chance_defaults
      # (The tables a full-text index keeps beside itself, by name: see below.)
      shadows = @database.index_shadows
      beside = (/(?<![\w$])(?:#{shadows.map { |name| Regexp.escape(name) }.join("|")})(?![\w$])/i unless shadows.empty?)
      # (Triggers and views that call a date function: see below.)
      timed_schema = @database.time_functions?
      # An app runs the same few statements over and over; each text is judged once.
      judged = {}
      home = Thread.current
      subscribers << ActiveSupport::Notifications.monotonic_subscribe("sql.active_record") do |_name, _start, _finish, _id, payload|
        next if payload[:name] == "SCHEMA"

        sql = payload[:sql].to_s
        @elsewhere ||= "SQL: #{sql}" unless Thread.current == home
        judged.clear if judged.size > 10_000
        kind, timed = judged.fetch(sql) do
          judged[sql] = [
            if sql.match?(Store::Sqlite::CLOCK) || Store::Sqlite.left_to_the_database(sql, clock_defaults) then :database_clock
            elsif sql.match?(CHANCE) || Store::Sqlite.left_to_the_database(sql, chance_defaults) then :database_chance
            elsif sql.match?(ELSEWHERE) then :connection_storage
            # What a full-text index gives out is state; how it is laid out in the
            # tables beside it is not (see Store::Sqlite). SQL that goes to those
            # tables itself sees, or changes, what no state holds.
            elsif beside && sql.match?(beside) then :index_layout
            end,
            sql.match?(TIME_FUNCTION)
          ]
        end
        # The word 'now' handed to SQL as a value. In a statement that calls a date
        # function, the function is what it is handed to (as far as can be told
        # here), and the database's clock is read. Once handed over anywhere, it
        # may be kept in a row and come to a date function later - one that
        # another statement calls, or a trigger, or a view - and that nothing here
        # can follow: from then on, date functions are not known to leave the
        # database's clock alone.
        word = !payload[:cached] && clock_word_bound?(payload)
        @clock_word ||= sql if word
        if kind.nil? && @clock_word
          if timed && word then kind = :database_clock
          elsif timed || timed_schema then kind = :clock_word
          end
        end
        @unseen[kind] ||= (kind == :clock_word ? [sql, @clock_word, timed] : [sql]) if kind
      end
      subscribers << ActiveSupport::Notifications.monotonic_subscribe(CACHE) do |name, _start, _finish, _id, payload|
        store = payload[:store].to_s
        next if store.empty? || store.end_with?("NullStore")
        # Reading counts only if something was there: a value left by an earlier run
        # (a file, a server) is as much outside the state as one written now.
        next if name.start_with?("cache_read.") && !payload[:hit]
        next if name.start_with?("cache_read_multi.") && Array(payload[:hits]).empty?

        # A memory store dies with its process. Any other store keeps what one
        # process wrote for the next one to read.
        kind = store.end_with?("::MemoryStore") ? :cache : :lasting_cache
        # (What Rails.cache is here is told too: a store of the app's own is not
        # switched off by the test environment's cache_store.)
        @unseen[kind] ||= [store, payload[:key].to_s, (::Rails.cache.class.name if defined?(::Rails) && ::Rails.respond_to?(:cache) && ::Rails.cache)]
        @cache_users << @performing.key if @performing && @cache_users.size < 64 && !@cache_users.include?(@performing.key)
      end
      remember_default_queue
      Chance.install
      Chance.listener = ->(what, place) { @unseen[:chance] ||= [what, place] }
      # See look: a write that Rails refuses inside a check block is noticed at the
      # moment the refusal is raised. (Switched on once; switching a trace on and
      # off around every check costs more than the checks do.)
      @refusals = TracePoint.new(:raise) do |point|
        @refused ||= point.raised_exception if @looking && point.raised_exception.is_a?(ActiveRecord::ReadOnlyError)
      end
      @refusals.enable
      # Every thread that begins while a block runs (see other_thread).
      @births = TracePoint.new(:thread_begin) { @begun&.push(Thread.current) }
      @births.enable
      # (A thread a library keeps for its own housekeeping - the one behind
      # Timeout, first started when the app first sets a limit - is nobody the app
      # is waiting for.)
      @clock.company = -> { @begun&.any? { |thread| thread.alive? && !thread.name.to_s.match?(HOUSEKEEPING) } }
      # A Ractor that is started while a block runs (see unit): where.
      @ractors = TracePoint.new(:call) do
        frame = caller_locations(2, 1)&.first
        @ractor ||= "#{frame&.absolute_path || frame&.path}:#{frame&.lineno}" if @begun
      end
      begin
        @ractors.enable(target: Ractor.method(:new))
      rescue ArgumentError
        @ractors = nil
      end
      yield
    ensure
      if subscribers
        @watched = false
        Chance.listener = nil
        @ractors&.disable
        @births&.disable
        @refusals&.disable
        subscribers.each { |subscriber| ActiveSupport::Notifications.unsubscribe(subscriber) }
      end
    end

    # True once the run has done something that rules out a proof.
    def troubled?
      @unseen.any? || @unexplorable_jobs.any?
    end

    # Called by the proof's request helpers (get, post, ...) after each request.
    def observe(response)
      return unless @observed && response

      location = response.headers["Location"].to_s
      @observed << [response.status, location.empty? ? nil : location.sub(/\?.*\z/m, "")]
    rescue StandardError
      nil
    end

    # Called by Proof#assert. An assertion that failed counts even if something
    # (a broad rescue, another thread) kept it from ending the block.
    def note_failure(failure)
      @noted << failure
    end

    def failures_noted
      @noted.size
    end

    def forget_failures_since(mark)
      @noted.slice!(mark..)
    end

    # Called when a block that may only look reaches for a record of what happened
    # earlier (sent mail, performed jobs). Such records are not part of any state.
    def peeked(what)
      @peeked ||= what
      raise Peeked, what
    end

    # True while a block that may only look is running.
    def looking?
      @looking ? true : false
    end

    private
      # ---- one block on its instance -------------------------------------------

      # A new instance of the proof, holding what a test's instance would hold at
      # this point: the instance variables and the browser of the current scene.
      def context
        self.ambient = @ambient
        instance = @proof.new
        @variables.each { |name, encoded| instance.instance_variable_set(name, Values.decode(encoded)) unless name == SAME }
        if (groups = @variables[SAME])
          Values.relink(groups, instance.method(:instance_variable_get), instance.method(:instance_variable_set))
        end
        open_browser(instance) if @browser
        instance
      end

      # Takes over what the block left on its instance and around it.
      def keep(instance, doing)
        @variables = settled(variables_of(instance, doing))
        @browser = browser_of(instance)
        @ambient = ambient_now
      end

      # A variable that names a record whose row is gone holds nothing from then on:
      # that is what the next block would be handed anyway.
      def settled(variables)
        return variables unless variables.any? { |_, encoded| Values.records?(encoded) }

        now = variables.transform_values { |encoded| Values.settle(encoded) }
        Values.exact(now.to_a) == Values.exact(variables.to_a) ? variables : now.freeze
      end

      # What a block left on its instance goes on to every later block, as in a
      # test. A record is handed on as "which record", and read again each time.
      # A name that Rails' test helpers use for themselves would not arrive.
      def variables_of(instance, doing)
        Proof::FRAMEWORK_VARIABLES.each do |name, kind|
          next if kind == :any || !instance.instance_variable_defined?(name)

          value = instance.instance_variable_get(name)
          next if value.nil? || (kind && Object.const_defined?(kind) && value.is_a?(Object.const_get(kind)))

          raise DefinitionError,
            "#{doing}이(가) #{name}에 값을 담았습니다. 이 이름은 Rails의 테스트 도우미가 쓰는 이름이라 다른 블록으로 전달되지 않습니다. 다른 이름을 써 주세요."
        end

        names = (instance.instance_variables - Proof::FRAMEWORK_VARIABLES.keys).sort
        same = Values.aliases(names.to_h { |name| [name, instance.instance_variable_get(name)] }, "#{doing}의 변수")
        encoded = names.to_h do |name|
          [name, Values.encode(instance.instance_variable_get(name), "#{doing}의 #{name}")]
        rescue DefinitionError => error
          raise DefinitionError, "#{error.message} 인스턴스 변수는 다음 블록으로 이어집니다. 블록 안에서만 쓰는 값이면 지역 변수에 담으세요."
        end
        encoded[SAME] = same unless same.empty?
        Values.exact(encoded.to_a) == Values.exact(@variables.to_a) ? @variables : encoded.freeze
      end

      # Runs a block that may only look, on an instance of its own. Returns
      # [value, nil], or [nil, check] where there is no value to go by: the block
      # did more than look or did not end well (an :error), or an assertion in it
      # failed (a :false). +block+ is where a location is taken from.
      def consult(description, block)
        where = block_location(block)
        instance = context
        value, disturbed = look(description, instance) { yield instance }
        return [nil, Check.new(:error, "확인 블록은 읽기만 해야 하는데 #{disturbed}.", where)] if disturbed

        if (failure = @noted.first)
          return [nil, Check.new(:error,
            "단언이 실패했는데도(#{failure.message.to_s.lines.first.to_s.strip}) 블록이 끝까지 실행되었습니다. " \
            "실패를 삼키는 rescue나 다른 스레드가 있으면 블록의 답을 믿을 수 없습니다.", where)]
        end

        [value, nil]
      rescue Proven::Error
        raise
      rescue Minitest::Skip
        [nil, Check.new(:error, "확인 블록 안에서는 skip을 쓸 수 없습니다. 참인지 거짓인지를 돌려주세요.", where)]
      rescue Minitest::UnexpectedError => wrapped
        error = wrapped.error
        raise error if passes_through?(error)
        return [nil, Check.new(:error, "확인 블록은 읽기만 해야 하는데 #{@disturbed}.", where)] if @disturbed

        # (An assertion that failed, as in a step: see #ended.)
        if said_not_to_raise?(error) && !proofs_own?(error)
          return [nil, Check.new(:false, "assert_nothing_raised 안에서 예외가 났습니다 — #{error.class}: #{error.message}", location(error, block))]
        end

        [nil, Check.new(:error, "확인 블록이 예외로 끝났습니다: #{error.class}: #{error.message}#{hint(error)}", location(error, block))]
      rescue *@failures => failure
        return [nil, Check.new(:error, "확인 블록은 읽기만 해야 하는데 #{@disturbed}.", where)] if @disturbed

        [nil, Check.new(:false, failure.message, location(failure, block))]
      rescue Unanswerable, Values::NotPlain => error
        return [nil, Check.new(:error, "확인 블록은 읽기만 해야 하는데 #{@disturbed}.", where)] if @disturbed

        [nil, Check.new(:error, error.message, where)]
      rescue Exception => error # rubocop:disable Lint/RescueException
        raise if passes_through?(error)
        return [nil, Check.new(:error, "확인 블록은 읽기만 해야 하는데 #{@disturbed}.", where)] if @disturbed

        [nil, Check.new(:error, "확인 블록이 예외로 끝났습니다: #{error.class}: #{error.message}#{hint(error)}", location(error, block))]
      end

      # ---- step properties --------------------------------------------------------

      # What a step property reads in the state the world is in now.
      def sight(property)
        value, refusal = consult(property.description, property.watch) { |instance| Values.plain(instance.instance_exec(&property.watch)) }
        refusal ? Sight.new(nil, unread(refusal)) : Sight.new(value, nil)
      end

      # An assertion that fails while the value is being read leaves no value.
      def unread(refusal)
        return refusal unless refusal.status == :false

        Check.new(:error, "걸음 전후에 읽는 값을 구하는 중에 단언이 실패했습니다: #{refusal.message.to_s.lines.first.to_s.strip}", refusal.location)
      end

      # One look: reads the value as it is now, and has the property compare it with
      # what it was. Returns the answer and what was read.
      #
      # What was read has to be what #sight gives in this state, whatever became of
      # the comparison: the next step starts from it. Where the look did not end
      # with an answer, the value is read once more, by itself.
      def judge(property, was)
        return [was.refusal, sight(property)] if was.refusal

        now = nil
        answer, refusal = consult(property.description, property.block) do |instance|
          now = Sight.new(Values.plain(instance.instance_exec(&property.watch)), nil)
          relate(instance, property, was.value, now.value)
        end
        return [unread(refusal), sight(property)] if refusal && now.nil?
        return [told(refusal, was.value, now.value), refusal.status == :false ? now : sight(property)] if refusal

        [answer ? Check.new(:true) : Check.new(:false, broken(property, was.value, now.value), block_location(property.block)), now]
      end

      # True or false, or no answer (Unanswerable).
      def relate(instance, property, was, now)
        case property.rule
        when :never_decreases then ordered(now, was, was, now)
        when :never_increases then ordered(was, now, was, now)
        else
          answer = instance.instance_exec(Values.plain(was), Values.plain(now), &property.block)
          return answer if answer == true || answer == false

          raise Unanswerable, not_an_answer(answer)
        end
      end

      # +greater+ is no less than +smaller+, for values that can be put in an order.
      def ordered(greater, smaller, was, now)
        answer = at_least(greater, smaller)
        return answer unless answer.nil?

        raise Unanswerable, "걸음 전의 값과 걸음 뒤의 값을 크기로 견줄 수 없습니다(#{passage(was, now)}). #{unordered(was, now)}"
      end

      # Whether +greater+ is no less than +smaller+; nil where the two cannot be
      # put in an order.
      #
      # Numbers compare with numbers, times and dates with each other. A set is no
      # less than another if it holds everything the other holds. A hash is no less
      # than another if it has every key of the other with a value that is no less:
      # Ruby's own Hash#>= wants those values equal, and would call a count that
      # went up "less".
      #
      # Strings are left out on purpose. Ruby orders them by their letters, which
      # is hardly ever the order that is meant ("pending" comes after "paid"), and
      # an order nobody meant proves and refutes the wrong things.
      #
      # A day and an instant are not put in an order either: which hour of which
      # zone the day stands for is the app's to say (Ruby reads it as midnight UTC).
      #
      # What did not change did not get smaller, whatever it is.
      def at_least(greater, smaller)
        case [family(greater), family(smaller)]
        when %i[hash hash]
          answers = smaller.map { |key, value| greater.key?(key) ? at_least(greater[key], value) : false }
          answers.include?(nil) ? nil : answers.all?
        when %i[set set] then greater.superset?(smaller)
        when %i[number number] then amount(greater) >= amount(smaller)
        when %i[instant instant], %i[day day]
          answer = greater >= smaller
          answer if answer == true || answer == false
        else
          true if greater.class == smaller.class && greater == smaller
        end
      rescue NoMethodError, ArgumentError, TypeError, RangeError
        nil
      end

      def family(value)
        case value
        when Hash then :hash
        when Set then :set
        when Numeric, ActiveSupport::Duration then :number unless value.respond_to?(:nan?) && value.nan?
        when Time, ActiveSupport::TimeWithZone then :instant
        when Date then :day
        end
      end

      # A number as itself, not as the nearest number of some other kind: a float
      # is the fraction it stands for (0.1 + 0.2 is more than three tenths).
      def amount(number)
        number = number.value if ActiveSupport::Duration === number
        number.is_a?(Float) && number.infinite? ? number : number.to_r
      end

      ORDERED = "견줄 수 있는 것은 수, 시각, 날짜, 기간, Set, 그리고 그런 값을 키마다 담은 해시입니다(같은 종류끼리)."
      FAMILIES = { number: "수", instant: "시각", day: "날짜", hash: "해시", set: "Set" }.freeze

      # What to return instead, said for the pair of values that could not be
      # compared: the whole values, or the two under one key of a hash.
      def unordered(was, now)
        keys, before, after = stumble(was, now, [])
        kinds = [family(before), family(after)]
        values = [before, after]
        advice =
          if values.any?(&:nil?) && keys.any?
            "nil은 크기가 없습니다. 값이 nil인 행은 빼고 돌려주세요(예: where.not(열: nil).pluck(:id, :열).to_h). 없던 키가 생기는 것은 줄어든 것이 아닙니다."
          elsif values.any?(&:nil?)
            "nil은 크기가 없습니다. 행이 없으면 nil이 되는 값(maximum, minimum, average)에는 .to_i나 || 0을 붙여 수를 돌려주세요."
          elsif values.any? { |value| value.is_a?(String) || value.is_a?(Symbol) }
            "문자열의 순서는 Proven이 알 수 없습니다(글자 순서로는 \"pending\"이 \"paid\"보다 뒤입니다). 순서를 수로 바꿔 돌려주세요" \
              "(예: %w[pending paid shipped].index(status))."
          elsif values.any?(Array)
            "배열은 어느 쪽이 큰지 정해져 있지 않습니다. 행마다 견주려면 id를 키로 한 해시를(예: Account.pluck(:id, :balance).to_h), " \
              "'있던 것이 빠지지 않는다'를 말하려면 Set을(예: Order.shipped.ids.to_set), 합계를 견주려면 수를(.sum) 돌려주세요."
          elsif values.any? { |value| value == true || value == false }
            "참·거짓의 앞뒤는 every_step으로 적으세요(예: every_step \"한번 참이면 계속 참\", watch: -> { … } do |was, now| !was || now end)."
          elsif values.any? { |value| value.is_a?(Numeric) && value.respond_to?(:nan?) && value.nan? }
            "NaN은 어느 수와도 견줄 수 없습니다."
          elsif kinds.sort == %i[day instant]
            "날짜와 시각은 견줄 수 없습니다. 날짜를 어느 시간대의 몇 시로 볼지는 앱이 정하는 일입니다(Ruby는 UTC 자정으로 봅니다). " \
              "둘 다 날짜로(.to_date) 또는 둘 다 시각으로(예: due_on.in_time_zone.end_of_day) 돌려주세요."
          elsif kinds.all? && kinds.uniq.size == 2
            "걸음 전의 값은 #{FAMILIES[kinds.first]}이고 걸음 뒤의 값은 #{FAMILIES[kinds.last]}입니다. 같은 종류의 값을 돌려주세요."
          end
        where = keys.any? ? "키 #{keys.map { |key| glimpse(key) }.join(" 안의 ")}에서 견줄 수 없습니다(#{glimpse(before)} → #{glimpse(after)})." : nil
        [where, advice, ORDERED].compact.join(" ")
      end

      # The pair that cannot be put in an order, found by going down into hashes:
      # [keys that lead to it, the value before, the value after].
      def stumble(was, now, keys)
        return [keys, was, now] unless was.is_a?(Hash) && now.is_a?(Hash)

        key = (was.keys & now.keys).find { |name| at_least(now[name], was[name]).nil? || at_least(was[name], now[name]).nil? }
        key.nil? ? [keys, was, now] : stumble(was[key], now[key], keys + [key])
      end

      def broken(property, was, now)
        case property.rule
        when :never_decreases then "줄어들었습니다(#{culprit(now, was, "빠진 것")}#{passage(was, now)})"
        when :never_increases then "늘어났습니다(#{culprit(was, now, "더해진 것")}#{passage(was, now)})"
        else "블록이 false를 돌려주었습니다(#{passage(was, now)})"
        end
      end

      # Where in a hash or a set the order was broken: the first key whose value is
      # not what the order asks for, or what the set lost or gained. (In both rules
      # +smaller+ is the side that has something the other lacks.)
      def culprit(greater, smaller, lost)
        if greater.is_a?(Hash) && smaller.is_a?(Hash)
          pair = smaller.find { |key, value| !greater.key?(key) || at_least(greater[key], value) == false } or return ""
          was, now = lost == "빠진 것" ? [smaller, greater] : [greater, smaller]
          key = pair.first
          "#{glimpse(key)}: #{was.key?(key) ? glimpse(was[key]) : "(없음)"} → #{now.key?(key) ? glimpse(now[key]) : "(없음)"}. "
        elsif greater.is_a?(Set) && smaller.is_a?(Set)
          "#{lost}: #{(smaller - greater).first(3).map { |item| glimpse(item) }.join(", ")}. "
        else
          ""
        end
      end

      # An assertion that failed in the comparison says what it has to say itself.
      def told(refusal, was, now)
        return refusal unless refusal.status == :false

        Check.new(:false, "#{refusal.message.to_s.rstrip}\n(#{passage(was, now)})", refusal.location)
      end

      def passage(was, now)
        "걸음 전: #{glimpse(was)}, 걸음 뒤: #{glimpse(now)}"
      end

      def glimpse(value)
        text = value.inspect
        text.size > 160 ? "#{text[0, 160]}…" : text
      end

      def act(step)
        action = @definition.action(step.action)
        instance = context
        gone = nil
        args = step.args.transform_values { |encoded| Values.decode(encoded) { |record| gone ||= record } }
        if gone
          return Outcome.new(:missing, nil, "#{gone["record"]}##{gone["id"]}이(가) 이 상태에는 없습니다", nil, 0)
        end

        outcome = finish(step.to_s, instance.method(:assertions), action.block) { call(instance, action.block, args) }
        keep(instance, step.to_s) if outcome.completed?
        outcome
      end

      def call(instance, block, args)
        if block.parameters.any? { |kind, _| %i[keyreq key keyrest].include?(kind) }
          instance.instance_exec(**args, &block)
        else
          instance.instance_exec(*args.values.first(block.parameters.size), &block)
        end
      end

      # A worker takes one waiting job of this shape off the queue and runs it, the
      # way every queue backend does: ActiveJob::Base.execute. If the job is due
      # later, time passes until then first.
      def work(step, fresh_job_id)
        self.ambient = @ambient
        index = waiting_keys.index { |_, key| key == step.key }
        return Outcome.new(:missing, nil, "이 작업은 큐에 없습니다", nil, 0) unless index

        job = @waiting.delete_at(index)
        data = unpack(job).select { |key, _| key.is_a?(String) }
        data["job_id"] = SecureRandom.uuid if fresh_job_id
        due = data["scheduled_at"] && Time.iso8601(data["scheduled_at"])
        if due && due > @clock.now # a worker never runs a job before it is due
          @clock.pass(due)
          @clock.went
        end
        outcome = finish(step.to_s, -> { 0 }, nil) { ActiveJob::Base.execute(data) }
        if outcome.completed?
          @ambient = ambient_now
          @variables = settled(@variables)
        end
        outcome
      end

      def finish(doing, assertions, block, &work)
        outcome = ended(doing, assertions, block, &work)
        outcome.seeds = Chance.seeds
        outcome
      ensure
        @waiting = @arrived if @arrived
      end

      def ended(doing, assertions, block)
        unit(doing) { yield }
        if (failure = @noted.first)
          return Outcome.new(:failed, failure.class.name, failure.message, location(failure, block), assertions.call, seen)
        end

        Outcome.new(:ok, nil, nil, nil, assertions.call, seen)
      rescue Proven::Error
        raise
      rescue Minitest::Skip => skip
        Outcome.new(:raised, "skip",
          "행동 안에서는 skip을 쓸 수 없습니다(#{skip.message}). 이 상태에서 할 일이 없으면 next로 블록을 끝내세요",
          location(skip, block), assertions.call, seen)
      rescue Minitest::UnexpectedError => wrapped
        # Rails' block assertions hand on what their block raised wrapped like this.
        # To assert_difference and its kind it is an exception, not a failed
        # assertion: they assert something else. An assert_nothing_raised that the
        # proof wrote is the proof saying "this does not raise" - there the
        # exception is that assertion failing, and it is looked into like any other.
        error = wrapped.error
        raise error if passes_through?(error)
        return its_own(error, block, assertions, seen) if proofs_own?(error)

        if said_not_to_raise?(error)
          return Outcome.new(:failed, error.class.name,
            "assert_nothing_raised 안에서 예외가 났습니다 — #{error.class}: #{error.message}", location(error, block), assertions.call, seen)
        end
        Outcome.new(:raised, error.class.name,
          "#{error.message} (assert_difference 같은 블록 단언 안에서 난 예외입니다. 예상한 예외라면 assert_raises를 예외가 나는 코드 바로 둘레에 쓰세요)",
          location(error, block), assertions.call, seen)
      rescue *@failures => failure
        Outcome.new(:failed, failure.class.name, failure.message, location(failure, block), assertions.call, seen)
      rescue Exception => error # rubocop:disable Lint/RescueException
        raise if passes_through?(error)
        return its_own(error, block, assertions, seen) if proofs_own?(error)

        Outcome.new(:raised, error.class.name, "#{error.message}#{hint(error)}", location(error, block), assertions.call, seen)
      end

      def its_own(error, block, assertions, seen)
        outcome = Outcome.new(:raised, error.class.name, "#{error.message}#{hint(error)}", location(error, block), assertions.call, seen)
        outcome.own = true
        outcome
      end

      # Did +error+ come out of an assert_nothing_raised that the proof (or a helper
      # of its) called? Rails' other block assertions run their block through
      # assert_nothing_raised as well, by way of _assert_nothing_raised_or_warn:
      # that one is theirs, not the proof's.
      def said_not_to_raise?(error)
        frames = error.backtrace || []
        frames.each_with_index.any? do |frame, index|
          frame.match?(NOTHING_RAISED) && !frames[index + 1].to_s.match?(OR_WARN)
        end
      end

      # A name the proof itself does not know (a helper that is not there, a typo)
      # says nothing about the app.
      def proofs_own?(error)
        error.is_a?(NameError) && error.receiver.is_a?(Proof)
      rescue ArgumentError
        false
      end

      # The answers the block got to its requests, in order (see Outcome).
      def seen
        (@observed || NOTHING).dup.freeze
      end

      def passes_through?(error)
        Runtime.passes_through?(error)
      end

      # Runs a block that may only look, and puts back whatever it moved all the
      # same. Returns the block's value and, if it did more than look, what it did.
      #
      # Rails refuses writes here (while_preventing_writes). The refusal is an
      # exception, and the block - or the app code it calls - may rescue it, so the
      # raise itself is watched for. A write that gets past Rails' refusal shows up
      # as a database that is no longer the same.
      def look(doing, instance)
        time = @clock.reading
        rows = @database.snapshot
        waiting = waiting_key(@waiting)
        @refused = nil
        @peeked = nil
        @disturbed = nil
        value = nil
        mailer = outbox
        sent = mailer&.deliveries
        begin
          mailer.deliveries = Outbox.new(self) if mailer
          @looking = true
          value = unit(doing, read_only: true) { yield }
        ensure
          @looking = false
          mailer.deliveries = sent if mailer
          @disturbed = disturbance(instance, time, rows, waiting)
        end
        [value, @disturbed]
      end

      # Puts back what a look-only block moved, and says what that was (nil if nothing).
      #
      # What a request made in such a block does to the browser's cookies, or to the
      # locale and time zone, is simply dropped with the block: the next block starts
      # from the scene again. Those are not for the block's author to avoid.
      def disturbance(instance, time, rows, waiting)
        blocked = @refused
        moved = @clock.base != time[0]
        @clock.put(time) # the readings the block took are taken back, too
        changed = @database.snapshot != rows
        @database.restore(rows) if changed
        queue = waiting_key(@arrived || [])
        self.ambient = @ambient

        if blocked
          "데이터베이스에 쓰려고 했습니다(#{blocked.message.to_s.lines.first.to_s.strip[0, 160]})"
        elsif changed then "데이터베이스를 바꿨습니다"
        elsif (queue - waiting).any? then "작업을 큐에 넣었습니다"
        elsif queue != waiting then "큐에서 기다리던 작업을 실행하거나 지웠습니다"
        elsif moved then "시계를 움직였습니다"
        elsif @peeked then @peeked
        elsif (name = variable_changed(instance))
          "인스턴스 변수 #{name}을(를) 바꿨습니다. 확인 블록에서 바꾼 값은 다음 블록으로 이어지지 않습니다(블록 안에서만 쓰는 값은 지역 변수에 담으세요)"
        end
      end

      # The name of an instance variable that no longer holds what the block was given.
      def variable_changed(instance)
        names = (instance.instance_variables - Proof::FRAMEWORK_VARIABLES.keys) | (@variables.keys - [SAME])
        names.find do |name|
          next true unless instance.instance_variable_defined?(name) && @variables.key?(name)

          Values.exact(Values.encode(instance.instance_variable_get(name), name)) != Values.exact(@variables[name])
        rescue DefinitionError
          true
        end
      end

      def not_an_answer(value)
        got = value.nil? ? "nil" : value.class.name
        "블록이 true나 false가 아닌 것(#{got})을 돌려주었습니다. 참인지 거짓인지로 끝나게 적어 주세요" \
          "(예: .none?, .exists?, == 0). 단언만으로 확인한다면 블록 끝에 true를 적으세요."
      end

      # Wraps a block exactly as Rails wraps a test (see the railtie of Active Support):
      # in the executor when the app says so, and otherwise between the resets Rails'
      # own test helpers make.
      # Not executor.wrap: that one is for entry points such as a request or a job. A
      # request made inside it ends it early, and an exception passing through it is
      # handed to the app's error reporter.
      #
      # Only while the block itself runs can the watchdog (see Explorer) interrupt.
      def unit(doing, read_only: false, &block)
        Chance.forget
        # (A block that only looks is given nothing and keeps nothing: see Tokens.)
        script = @drawing unless read_only
        @drawing = nil if script
        @arrived = nil
        @noted = []
        @busy_with = doing
        @expected = []
        @observed = []
        @begun = []
        @ractor = nil
        @elsewhere = nil
        load_queues
        guarded = -> { Thread.handle_interrupt(Stuck => :immediate, &block) }
        body = read_only ? -> { ActiveRecord::Base.while_preventing_writes(true, &guarded) } : guarded
        finished = false
        @busy_since = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        @clock.worldly = true
        Tokens.begin(script.first) if script
        begin
          value =
            if Rails.application.config.active_support.executor_around_test_case
              Rails.application.executor.perform(&body)
            else
              between_resets(&body)
            end
          finished = true
          value
        ensure
          @drawn = Tokens.finish if script
          @clock.worldly = false
          @busy_since = nil
          # Before anything else is touched: a thread still at work may be using it,
          # and then nothing after this block can be relied on, however it ended.
          # If every such thread has ended, an assertion that failed (on whichever
          # thread) or an exception the block ends with is still what gets reported:
          # it happened, and it counts only if it happens again from the very start.
          site, running = other_thread
          if @ractor
            raise Unsupported,
              "앱이 Ractor를 시작했습니다(#{@ractor.delete_prefix("#{Rails.root}/")}). Ractor 안에서 하는 일은 그 블록이 끝난 뒤를 포함해 " \
              "언제든 일어날 수 있고, Proven은 블록 하나를 한 걸음으로 보기 때문에 그 사이사이를 따라갈 수 없습니다. 게다가 Ractor 안에서 읽는 " \
              "시각은 Proven의 시계가 아니라 운영체제의 시계이고, 거기서 뽑는 무작위 수는 Proven에 들리지 않습니다. " \
              "나중에 할 일을 Active Job으로 큐에 넣으면(perform_later) '나중에 실행되는 걸음'으로 확인할 수 있습니다."
          end
          if site && (running || (finished && @noted.empty?))
            raise Unsupported,
              "앱이 다른 스레드에서 일을 했습니다(#{site.to_s.delete_prefix("#{Rails.root}/").gsub(/\s+/, " ")[0, 160]}). 스레드가 하는 일은 " \
              "그 블록이 끝난 뒤를 포함해 언제든 일어날 수 있는데, Proven은 블록 하나를 한 걸음으로 보기 때문에 그 사이사이를 따라갈 수 없습니다. " \
              "스레드가 블록 안에서 끝났더라도 마찬가지입니다(늘 그 안에 끝난다고 확인할 방법이 없습니다). " \
              "나중에 할 일을 Active Job으로 큐에 넣으면(perform_later) '나중에 실행되는 걸음'으로 확인할 수 있습니다."
          end
          @arrived = take_jobs
          clear_mail unless @looking
          complaint = settle
          # If the block is already ending with an exception, that is what gets reported.
          raise Unsupported, complaint if complaint && finished
        end
      end

      # Where the app did something on a thread other than this one, if it did, and
      # whether such a thread is still alive: a thread it started while the block
      # ran (whether or not that thread has ended), a thread that is running the
      # app's code right now, or SQL that came from another thread. Threads that
      # libraries keep for themselves (a pool's idle workers, a timer) are not the app's.
      def other_thread
        root = "#{Rails.root}/"
        vendor = "#{root}vendor/"
        proof = "#{@proof.source_file}:"
        ours = ->(place) { place && ((place.start_with?(root) && !place.start_with?(vendor)) || place.start_with?(proof)) }
        begun = @begun || NOTHING
        @begun = nil
        elsewhere = @elsewhere
        @elsewhere = nil

        site = nil
        running = false
        (begun + Thread.list).uniq.each do |thread|
          next if thread == Thread.current || thread.name.to_s.start_with?("proven")

          born = Runtime.birthplace(thread)
          born = nil unless ours.call(born)
          frame = thread.alive? ? thread.backtrace&.find(&ours) : nil
          next unless born || frame

          site ||= born || frame[/\A.+?:\d+/]
          running ||= thread.alive?
        end
        [site || elsewhere, running]
      end

      # What Rails does around a test in an app that does not want its tests wrapped
      # in the executor. Rails' own helpers are called, not copied: what they reset,
      # and how, differs from one Rails line to the next.
      def between_resets
        @resets ||= begin
          require "active_support/current_attributes/test_helper"
          require "active_support/execution_context/test_helper"
          hooks = Module.new do
            def before_setup; end

            def after_teardown; end
          end
          Class.new do
            include hooks
            include ActiveSupport::CurrentAttributes::TestHelper
            include ActiveSupport::ExecutionContext::TestHelper
          end.new
        end
        @resets.before_setup
        begin
          yield
        ensure
          @resets.after_teardown
        end
      end

      # A value that setup put into Current is gone when setup ends, as it is when a
      # request ends. A test would still see it; here every block is a unit of its
      # own. Saying nothing would leave actions that run as nobody.
      def refuse_leftovers(instance)
        session = instance.instance_variable_get(:@integration_session)
        return if session && session.request_count.to_i.positive? # a request sets Current as the app means it to

        left = current_attributes_set
        return if left.empty?

        raise DefinitionError,
          "setup이 끝날 때 #{left.join(", ")}에 값이 남아 있습니다. Current에 넣은 값은 블록이 끝나면 지워지므로" \
          "(요청 하나가 끝날 때처럼) 행동과 확인 블록에서는 보이지 않습니다. 그 값이 필요한 블록 안에서 넣어 주세요. " \
          "setup 안에서만 필요했다면 Current.set(...) do ... end로 감싸면 됩니다."
      end

      def current_attributes_set
        instances = ActiveSupport::CurrentAttributes.send(:current_instances) || {}
        instances.values.flat_map do |current|
          defaults = current.class.defaults
          current.attributes.filter_map do |name, value|
            default = defaults[name]
            next if value.nil? || default.is_a?(Proc) || value == default

            "#{current.class.name}.#{name}"
          end
        end
      rescue StandardError
        []
      end

      # What a Rails test's teardown does for the test-only stand-ins, and a look at
      # whether the block left the world in a shape that can be judged at all.
      # Returns what is wrong, if anything.
      def settle
        connections = ActiveRecord::Base.connection_handler.connection_pool_list(:writing).flat_map(&:connections)
        # A connection in the hands of another living thread (a library's worker) is
        # left alone: reaching into it could wait for that thread forever.
        connections = connections.reject do |connection|
          owner = connection.owner
          owner && owner != Thread.current && owner.alive?
        end
        open = connections.select { |connection| connection.transaction_open? || raw_transaction?(connection) }
        if open.any?
          # Rolled back, as a test's teardown would, so that nothing stays locked.
          open.each do |connection|
            connection.rollback_transaction while connection.transaction_open?
            connection.rollback_db_transaction if raw_transaction?(connection)
          end
          return "블록이 데이터베이스 트랜잭션을 연 채로 끝났습니다(열려 있던 트랜잭션은 되돌렸습니다). 이 상태로는 판정을 내릴 수 없습니다."
        end

        if (stranger = @database.stranger)
          return "블록이 설정(database.yml)에 없는 데이터베이스(#{stranger})에 연결했습니다. 그 데이터베이스의 내용은 Proven이 상태로 보지 못합니다."
        end

        case @clock.disturbed
        when :replaced
          "블록이 Proven의 시계 위에 다른 시계를 걸어 놓은 채로 끝났습니다(Rails의 travel_to·freeze_time을 증명이 아닌 다른 객체에서 부르고 " \
            "되돌리지 않았습니다). 그 시계는 Proven이 따라가는 상태 밖에 있어서 걸음마다 되돌리지 못합니다. 증명 안에서 travel / travel_to를 쓰세요."
        when :moved
          "시계를 바꾸는 다른 도구(Timecop 같은 것)가 시간을 멈추거나 움직여 놓은 채입니다 - 이 블록에서 그랬거나, 그 전부터(앱이 부팅할 때나 " \
            "증명 파일이 읽은 test_helper에서) 그랬습니다. 그 도구가 붙들고 있는 시각은 Proven이 따라가는 상태 밖에 있습니다: travel로 " \
            "움직이지 않고, 걸음마다 되돌려지지도 않습니다. 증명 안에서는 Timecop.travel 대신 travel / travel_to를, Timecop.freeze 대신 " \
            "clock을 쓰세요. (블록을 받는 형태 - Timecop.travel(t) { ... } - 는 블록이 끝나면 시계가 돌아오므로 그대로 실행됩니다: 그 안에서 " \
            "앱은 실제로 그렇게 실행할 때처럼 그 도구가 정한 시각을 봅니다.)"
        end
      end

      # A transaction begun behind Active Record's back (begin_db_transaction, raw
      # SQL). Only looked at, through the driver's own handle: asking the adapter
      # for it would change how the adapter behaves afterwards.
      def raw_transaction?(connection)
        raw = connection.instance_variable_get(:@raw_connection)
        raw.respond_to?(:transaction_active?) && raw.transaction_active?
      end

      # ---- sent mail -------------------------------------------------------------

      # Where mail goes in the test environment. In an app with Action Mailer, the
      # mail library's test mailer is loaded up front (Action Mailer itself is not):
      # were it first loaded in the middle of a look-only block, that block would
      # read a list nobody guards.
      def outbox
        return @outbox if defined?(@outbox) && @outbox
        return nil unless defined?(::Mail) && ::Mail.autoload?(:TestMailer).nil? && ::Mail.const_defined?(:TestMailer, false)

        @outbox = ::Mail::TestMailer
      end

      def find_outbox
        return unless defined?(::ActionMailer)

        require "mail"
        @outbox = ::Mail::TestMailer
      end

      # Every block starts with an empty outbox, as a mailer test does.
      def clear_mail
        outbox&.deliveries&.clear
      end

      # ---- the locale and the time zone ------------------------------------------

      # Both outlive a request that sets them without setting them back (they belong
      # to the thread, not the request), so they are carried like everything else.
      def ambient_now
        [I18n.locale, Time.zone&.name]
      end

      def ambient=(wanted)
        return if wanted.nil? || wanted == ambient_now

        I18n.locale = wanted[0]
        Time.zone = wanted[1] == Time.zone_default&.name ? nil : wanted[1]
      end

      # ---- the browser -----------------------------------------------------------

      # What the block's integration session holds now. A session the block never
      # touched is the one it was given.
      def browser_of(instance)
        session = instance.instance_variable_get(:@integration_session)
        return @browser if session.nil?

        settings = [session.host, session.https? ? true : false, session.remote_addr, session.accept, session.default_url_options].freeze
        cookies = session.cookies.instance_variable_get(:@cookies)
        unless cookies.is_a?(Array) && cookies.all? { |cookie| cookie.respond_to?(:raw) && cookie.respond_to?(:to_h) }
          raise Unsupported, "통합 세션의 쿠키를 읽을 수 없습니다(이 rack-test 버전은 다루지 못합니다). 쿠키가 이어지는 세계는 확인할 수 없습니다."
        end
        return nil if cookies.empty? && settings == pristine_settings

        read = cookies.map { |cookie| meaning(cookie, settings) }
        meanings = cookies.zip(read).map { |cookie, (meant, _)| [cookie.name, cookie.to_h.reject { |name, _| name == "value" }, meant] }
        tokens = read.flat_map(&:last).freeze
        key =
          begin
            Values.exact([settings, meanings])
          rescue TypeError
            raise Unsupported, "통합 세션의 설정(default_url_options 등)에 상태로 담을 수 없는 값이 있습니다."
          end
        # The same browser as before only if the app would also find the same
        # tokens in it. (After reset_session the session reads the same but its id
        # is another one: the next block must be handed the new one, as the real
        # browser would hold it.)
        return @browser if @browser && @browser.key == key && @browser.tokens == tokens

        Browser.new(settings, cookies.dup.freeze, key, shown_browser(settings, meanings), tokens, meanings.freeze)
      end

      def open_browser(instance)
        session = instance.integration_session
        host, https, remote_addr, accept, url_options = @browser.settings
        session.host!(host)
        session.https!(https)
        session.remote_addr = remote_addr
        session.accept = accept
        session.default_url_options = Marshal.load(Marshal.dump(url_options)) unless session.default_url_options == url_options
        jar = session.cookies
        @browser.cookies.each { |cookie| jar << cookie }
      end

      def pristine_settings
        @pristine_settings ||= begin
          fresh = @proof.new.integration_session
          [fresh.host, false, fresh.remote_addr, fresh.accept, fresh.default_url_options].freeze
        end
      end

      # What the app would read from a cookie. Rails encrypts a cookie afresh every
      # time it writes it, so the bytes differ even when nothing changed. The same
      # goes for the values Rails draws at random and keeps in the session (DRAWN):
      # that one is there is kept, which one it is is not. This rests on the app
      # treating them as Rails does, as tokens that mean nothing in themselves -
      # which the second run checks, by drawing other ones (see Explorer#derive).
      # Two browsers are the same browser when the app reads the same from both.
      DRAWN = %w[session_id _csrf_token].freeze

      # [what the cookie means, the tokens drawn at random that it carries]
      #
      # A cookie past its expiry date is not sent any more, and Rails would not read
      # it if it were. It still is the cookie it was: what it held is read as of the
      # last second it was good for, and it is marked as lapsed. (Taking it by its
      # raw text instead would tell apart two browsers that differ only in how
      # their cookie happened to be encrypted.)
      def meaning(cookie, settings)
        @meanings.clear if @meanings.size > 50_000
        @meanings[[cookie.raw, @clock.base]] ||=
          if (lapsed = cookie.expires) && lapsed < @clock.now
            now = @clock.reading
            begin
              @clock.travel_to(lapsed - 1)
              meant, tokens = read_cookie(cookie, settings)
              [meant + [:lapsed], tokens]
            ensure
              @clock.put(now)
            end
          else
            read_cookie(cookie, settings)
          end
      end

      def read_cookie(cookie, settings)
        url = "#{settings[1] ? "https" : "http"}://#{settings[0]}/"
        env = Rails.application.env_config.merge(Rack::MockRequest.env_for(url, "HTTP_COOKIE" => cookie.raw))
        jar = ActionDispatch::Request.new(env).cookie_jar
        kind = :encrypted
        value = jar.encrypted[cookie.name]
        if value.nil?
          kind = :signed
          value = jar.signed[cookie.name]
        end
        return [[:plain, cookie.value], NOTHING] if value.nil?

        tokens = NOTHING
        if value.is_a?(Hash) && cookie.name == session_cookie
          tokens = DRAWN.filter_map { |key| value[key].to_s if value.key?(key) }
          value = value.to_h { |key, entry| [key, DRAWN.include?(key) ? :drawn : entry] }
        end
        Marshal.dump(value)
        [[kind, value], tokens]
      rescue StandardError
        [[:plain, cookie.value], NOTHING]
      end

      # The name of the cookie that holds the whole session, if the app keeps its
      # sessions in a cookie (Rails' default).
      def session_cookie
        return @session_cookie if defined?(@session_cookie)

        config = Rails.application.config
        store = config.session_store
        @session_cookie =
          if store.is_a?(Class) && store <= ActionDispatch::Session::CookieStore
            config.session_options[:key].to_s
          end
      end

      def shown_browser(settings, meanings)
        shown = {}
        %w[host https remote_addr accept default_url_options].each_with_index do |name, position|
          shown[name] = settings[position].inspect unless settings[position] == pristine_settings[position]
        end
        meanings.each do |name, _, (_, value, lapsed)|
          value = value.reject { |key, entry| key == "session_id" && entry == :drawn } if value.is_a?(Hash)
          shown["쿠키 #{name}"] = (value.is_a?(String) ? value[0, 60].inspect : value.inspect.gsub(":drawn", "(무작위 값)")) +
            (lapsed ? " (만료됨)" : "")
        end
        shown
      end

      # ---- what a step changed besides rows, for a person to read ------------------

      def scene_changes(before, after, step)
        changes = []
        gone = before.jobs.map(&:shape)
        gone.delete_at(gone.index(step.job) || gone.size) if step.is_a?(JobStep)
        came = after.jobs.map(&:shape)
        gone.each { |shape| (index = came.index(shape)) ? came.delete_at(index) : changes << note("큐", "- #{Runtime.show_job(shape)}") }
        came.each { |shape| changes << note("큐", "+ #{Runtime.show_job(shape)}") }

        (before.variables.keys | after.variables.keys).each do |name|
          from = before.variables[name]
          to = after.variables[name]
          next if Values.exact(from) == Values.exact(to)
          next changes << note("변수", "두 변수가 같은 객체(배열·해시·문자열)를 가리키는 자리가 달라졌습니다") if name == SAME

          changes << note("변수", "#{name}: #{before.variables.key?(name) ? Values.show(from) : "(없음)"} → #{after.variables.key?(name) ? Values.show(to) : "(없음)"}")
        end

        from = before.browser&.shown || {}
        to = after.browser&.shown || {}
        (from.keys | to.keys).each do |name|
          changes << note("브라우저", "#{name}: #{from.fetch(name, "(없음)")} → #{to.fetch(name, "(없음)")}") unless from[name] == to[name]
        end
        if before.browser && after.browser && before.browser.tokens.any? && before.browser.tokens != after.browser.tokens
          changes << note("브라우저", "세션의 무작위 값(세션 id·CSRF 토큰)이 새로 뽑혔습니다")
        end

        unless before.ambient == after.ambient
          names = ["I18n.locale", "Time.zone"]
          2.times do |position|
            next if before.ambient[position] == after.ambient[position]

            changes << note("환경", "#{names[position]}: #{before.ambient[position].inspect} → #{after.ambient[position].inspect}")
          end
        end
        changes
      end

      def note(about, text)
        Database::Change.new(about, :note, nil, text)
      end

      # ---- SQL that cannot be followed ---------------------------------------------

      def clock_word_bound?(payload)
        binds = payload[:type_casted_binds]
        binds = binds.call if binds.respond_to?(:call)
        Array(binds).any? { |value| value.is_a?(String) && value.match?(CLOCK_WORD) }
      rescue StandardError
        false
      end

      # ---- the queue -----------------------------------------------------------

      def waiting_key(jobs)
        jobs.map { |job| Values.exact(job.shape) }.sort
      end

      # Every waiting job with the key a JobStep for it carries.
      def waiting_keys
        marks, = chronology(@database.snapshot)
        @waiting.map { |job| [job, "job:#{Values.exact(Timeline.key(job.profile, marks))}"] }
      end

      # What the fractions of all the times in the current state count as (see
      # Timeline.marks), and which of them are the clock's, in ascending order.
      def chronology(snapshot)
        ranks = Timeline.ranks(snapshot.profiles + @waiting.map(&:profile) + [variables_profile, browser_profile])
        own = ranks.empty? ? Clock::NONE : ranks.each_key.select { |fraction| @clock.own?(fraction) }.freeze
        last = 0
        marks = Timeline.marks(ranks) do |fraction|
          next last += 1 if last < own.size && own[last] == fraction

          @least_written = fraction if @least_written.nil? || fraction < @least_written
          false
        end
        [marks, own]
      end

      # Before anything more is run in the state the world is in: which of its
      # times are the clock's is settled now, so that what the clock hands out from
      # here on is told apart from what stood there already. (A state the caller
      # just put back, or just asked the key of, has been taken stock of.)
      def take_stock
        return if @taken_stock

        _, own = chronology(@database.snapshot)
        @clock.settle(own)
        @taken_stock = true
      end

      def variables_profile
        @variables_profile = [@variables, Timeline.of(@variables.to_a)] unless @variables_profile&.first.equal?(@variables)
        @variables_profile.last
      end

      def browser_profile
        @browser_profile = [@browser, Timeline.of(@browser&.key)] unless @browser_profile && @browser_profile.first.equal?(@browser)
        @browser_profile.last
      end

      # Is the world as it is now (+now+ holds its rows) the state with the rows
      # +rows+ and the scene +scene+, as it stood at the second +second+ - going
      # by what makes two states one state (see #state_key): the times by their
      # second and by the order they come in, and everything else as it is?
      def that_state?(now, rows, scene, second)
        pairs = [{}, {}]
        (second.nil? || second == @clock.base) && apart_from_tokens(now, rows, scene, pairs).nil? && pairs.first.empty?
      end

      # The job step +step+ of a run that listed it in the world +rows+, +scene+,
      # as this run has it (see #step_as_here), or +step+ itself if this run has
      # no such job: the waiting job that was given, for every text the other
      # one was given that stood in the rows, the text standing there now. If
      # there is none (a job is not always given such a value whole: the id of a
      # record is given inside a longer text), it is a waiting job that is the
      # same but for values made of random bytes - the one at the same place in
      # the queue if that is one, since two runs of the same steps put their jobs
      # on the queue in the same order.
      def job_as_here(step, rows, scene)
        waiting = waiting_keys
        return step if waiting.any? { |_, key| key == step.key }

        now = @database.snapshot
        moved = lambda do |value|
          case value
          when String then standing(value, rows, now) { nil }
          when Array then value.map(&moved)
          when Hash then value.transform_values(&moved)
          else value
          end
        end
        wanted = job_form(moved.call(step.job))
        job, key = waiting.find { |candidate, _| job_form(candidate.shape) == wanted }
        unless job
          bare = ->(shape) { Timeline.timeless(["job", shape]) }
          theirs = bare.call(step.job)
          alike = waiting.each_with_index.select { |(candidate, _), _| Tokens.anew?(theirs, bare.call(candidate.shape)) }
          place = scene.jobs.index { |known| Values.exact(known.shape) == Values.exact(step.job) }
          (job, key), = alike.find { |_, index| index == place } || alike.first
        end
        return step unless job

        here = JobStep.new(job.shape, key, step.place)
        here.drawn = step.drawn
        here.stood = drawn_places(job.shape["arguments"], rows)
        here
      end

      # Where the texts in +given+ (what a waiting job of this run was given) stand
      # in this run's rows - those of them that are other texts than the ones
      # standing in the same places of the rows +rows+ of another run: the values
      # that are drawn anew in every run. { text => place }, or nil if there is none.
      #
      # A record a job was given is written on the queue as its address (GlobalID,
      # gid://app/Model/id): the id stands inside a longer text, and in the rows
      # it stands in the form the model keeps it in. For such an address the place
      # is the one its id is kept at, and the place says whose id it is
      # ("record" => "Model"): whoever takes the steps again finds the job that
      # was given the record standing there.
      def drawn_places(given, rows)
        now = @database.snapshot
        places = places_in(now)
        found = {}
        place = lambda do |value|
          image, table, rowid, cell = places[value]
          next unless image

          there = rows.images[image].tables[table]&.find { |row| row.first == rowid }&.at(cell)
          next if there == value || !there.instance_of?(String)

          column = @database.stores[image].tables.find { |known| known.name == table }&.columns&.at(cell - 1)
          { "table" => table, "rowid" => rowid, "column" => column.to_s }
        end
        walk = lambda do |value|
          case value
          when String
            if (stands = place.call(value)) then found[value] ||= stands
            elsif (record = addressed(value)) && (own = own_place(record["record"], kept = kept_id(record), now))
              # (Only where the record's own row keeps the id, and the other run
              # kept another id there: an id that is the same in every run is
              # given as it is written.)
              there = cell_at(rows, own)
              found[value] ||= own.merge("record" => record["record"]) if there != kept && there.instance_of?(String)
            end
          when Array then value.each(&walk)
          when Hash then value.each_value(&walk)
          end
        end
        walk.call(given)
        found.empty? ? nil : found.freeze
      end

      # The record whose address (GlobalID) +text+ is, as a step is given a record
      # ({ "record" => class name, "id" => id as the model hands it out }); nil for
      # any other text.
      def addressed(text)
        return unless text.start_with?("gid://") && defined?(::GlobalID)

        address = ::GlobalID.parse(text) or return
        { "record" => address.model_name.to_s, "id" => address.model_id.to_s }
      rescue ::StandardError
        nil
      end

      # +encoded+ (what a step was given) with every text in it that stood
      # somewhere in the rows +rows+ replaced by the text that stands in the same
      # place of the rows +now+ - where that is another text which differs from it
      # as one value made of random bytes differs from another (as long, and
      # different enough: see Tokens.unlike). The block is told each such place.
      def standing(encoded, rows, now, &told)
        case encoded
        when String
          place = places_in(rows)[encoded] or return encoded
          image, table, rowid, cell = place
          here = now.images[image].tables[table]&.find { |row| row.first == rowid }&.at(cell)
          return encoded unless here.instance_of?(String) && here != encoded && Tokens.anew?(encoded, here)

          column = @database.stores[image].tables.find { |known| known.name == table }&.columns&.at(cell - 1)
          told.call({ "table" => table, "rowid" => rowid, "column" => column.to_s })
          here.frozen? ? here : here.dup.freeze
        when Array then encoded.map { |item| standing(item, rows, now, &told) }
        when Hash
          if encoded.key?("record") then encoded["id"].is_a?(String) ? encoded.merge("id" => standing_id(encoded, rows, now, &told)) : encoded
          elsif encoded.key?("hash")
            { "hash" => encoded["hash"].map { |key, item| [standing(key, rows, now, &told), standing(item, rows, now, &told)] } }
          else encoded
          end
        else encoded
        end
      end

      # The same for the id of a record (+encoded+: what a step was given for the
      # record). A model may keep its ids in another form than it hands them out
      # in - sixteen bytes for a UUID that it writes as twenty-five letters - and
      # then it is the kept form that stands in the rows: the model's own type
      # for its key says what is kept for an id, and what id is handed out for
      # what is kept. (The record's class is loaded for that here, a moment
      # before the step that was given the record would load it.)
      def standing_id(encoded, rows, now, &told)
        id = encoded["id"]
        here = standing(id, rows, now, &told)
        return here unless here == id && !places_in(rows).key?(id)

        kept = kept_id(encoded)
        return id unless !kept.equal?(id) && places_in(rows).key?(kept)

        kept_here = standing(kept, rows, now, &told)
        model = encoded["record"].safe_constantize
        handed = kept_here.equal?(kept) ? id : model.type_for_attribute(model.primary_key).deserialize(kept_here)
        handed.instance_of?(String) ? handed.dup.freeze : id
      rescue ::StandardError
        id
      end

      # Where each text of the rows +rows+ stands (the first place, for one that
      # stands in several): { text => [database, table, rowid, cell] }.
      def places_in(rows)
        return @places.last if @places&.first.equal?(rows)

        places = {}
        rows.images.each_with_index do |image, index|
          image.tables.each do |table, lines|
            lines.each do |line|
              line.each_with_index { |cell, position| places[cell] ||= [index, table, line.first, position] if position.positive? && cell.instance_of?(String) }
            end
          end
        end
        @places = [rows, places]
        places
      end

      def test_queue?(adapter)
        defined?(ActiveJob::QueueAdapters::TestAdapter) && adapter.is_a?(ActiveJob::QueueAdapters::TestAdapter)
      end

      # Only looks at Active Job if the app has already loaded it; a job class that
      # is loaded later announces its queue with its first job.
      def remember_default_queue
        return unless defined?(ActiveJob) && ActiveJob.autoload?(:Base).nil? && ActiveJob.const_defined?(:Base)

        adapter = ActiveJob::Base.queue_adapter
        return unless test_queue?(adapter)

        @queues << adapter
        take_jobs # whatever was left there before the run is not part of any world
        @unexplorable_jobs.clear
      end

      # While a block runs, the waiting jobs are where a test would find them: in
      # the test adapter of their class. (A copy each time: the app may change what
      # it finds there.)
      def load_queues
        @waiting.each do |job|
          entry = unpack(job)
          adapter = entry[:job].queue_adapter
          unless test_queue?(adapter)
            raise Unsupported, "#{job.shape["job_class"]}의 큐 어댑터가 실행 중에 바뀌었습니다(#{adapter.class.name}). 기다리던 작업을 이어서 탐색할 수 없습니다."
          end

          @queues << adapter unless @queues.any? { |queue| queue.equal?(adapter) }
          adapter.enqueued_jobs << entry
          @expected << entry["job_id"]
        end
      end

      # The waiting job as Rails' test adapter keeps it: a copy each time. Reading it
      # loads the job's class, as putting the job on the queue did in the process
      # that did so. The process that only hands states from one piece of work to
      # the next never reads it, and so stays what it is meant to be: an app that
      # has loaded nothing.
      def unpack(job)
        Marshal.load(job.entry)
      end

      # Moves everything that waits out of the test adapters again: what waited
      # before the block and is still there, and what the block added.
      #
      # Every job that waited before the block, and every job the block put on the
      # queue, must be there now. One that is not was run on the spot or thrown
      # away - by a test helper (perform_enqueued_jobs, assert_performed_jobs,
      # assert_emails, clear_enqueued_jobs) or by the adapter's own settings. Either
      # way, what that job does when it runs later is no longer explored.
      def take_jobs
        performed = []
        entries = @queues.flat_map do |queue|
          performed.concat(queue.performed_jobs.map { |entry| entry["job_id"] })
          queue.performed_jobs.clear
          waiting = queue.enqueued_jobs.dup
          queue.enqueued_jobs.clear
          waiting
        end
        missing = @expected - entries.map { |entry| entry["job_id"] } - performed
        @expected = []
        unless @looking
          # (A job run on the spot may be back on the queue by now: retry_on.)
          @unexplorable_jobs[:performed] += 1 if performed.any?
          @unexplorable_jobs[:removed] += 1 if missing.any?
        end
        entries.map do |entry|
          data = entry.select { |key, _| key.is_a?(String) }
          shape = data.except(*RANDOM_JOB_KEYS).freeze
          Waiting.new(shape, Marshal.dump(entry).freeze, Timeline.of(shape))
        end
      end

      # ---- where things happened ------------------------------------------------

      # The frame of the user's own code closest to where the error happened.
      def location(error, block)
        frames = error.backtrace_locations || []
        file, line = block&.source_location
        frame = frames.find { |candidate| candidate.path == file } if file
        frame ||= frames.find { |candidate| candidate.path.to_s.start_with?("#{Rails.root}/") } unless file
        return "#{relative(frame.path)}:#{frame.lineno}" if frame

        file ? "#{relative(file)}:#{line}" : nil
      end

      def block_location(block)
        file, line = block.source_location
        "#{relative(file)}:#{line}"
      end

      # The line of the proof's own file that +error+ came through, as it is written.
      def written(error)
        file = @proof.source_file or return nil
        frame = (error.backtrace_locations || []).find { |candidate| candidate.absolute_path == file } or return nil
        File.foreach(file).with_index(1) { |line, number| return line if number == frame.lineno }
        nil
      rescue SystemCallError
        nil
      end

      # A method the proof called and does not have: says where the app's tests
      # define a helper of that name, if they do. (A proof is not a test class, so
      # what is written into ActiveSupport::TestCase itself does not reach it.)
      def helper_hint(name)
        if Dir[Rails.root.join("{test,spec}/fixtures/#{name}.{yml,yaml}").to_s].any?
          return " (#{name}(...)는 fixture를 읽는 테스트 도우미입니다. 증명은 fixture를 불러오지 않습니다: 증명의 세계는 빈 데이터베이스에서 " \
            "setup이 만드는 것으로 시작합니다. setup에서 #{name.to_s.classify}.create!(...)로 만들고, 다른 블록에서도 쓰려면 인스턴스 변수에 담으세요)"
        end

        where = nil
        [::ActiveSupport::TestCase, (::ActionDispatch::IntegrationTest if defined?(::ActionDispatch::IntegrationTest))].compact.each do |tests|
          next unless tests.method_defined?(name) || tests.private_method_defined?(name)

          file, line = tests.instance_method(name).source_location
          where ||= "#{relative(file)}:#{line}" if file
        end
        definition = /\A\s*def\s+#{Regexp.escape(name.to_s)}(?![\w?!=])/
        files = [Rails.root.join("test/test_helper.rb").to_s] + Dir[Rails.root.join("test/{test_helpers,support}/**/*.rb").to_s].sort
        files.each do |file|
          break if where
          next unless File.file?(file)

          File.foreach(file).with_index(1) { |line, number| where ||= "#{relative(file)}:#{number}" if line.match?(definition) }
        end
        return "" unless where

        " (#{name}은(는) #{where}에 정의된 테스트 도우미입니다. 증명 클래스는 테스트 클래스(ActiveSupport::TestCase)를 상속하지 않으므로, " \
          "모듈에 담긴 도우미만 증명 클래스에서 include 해서 쓸 수 있습니다. class ActiveSupport::TestCase 안에 직접 정의한 메서드라면 " \
          "모듈로 옮겨서 테스트와 증명 양쪽에서 include 하세요)"
      rescue SystemCallError, ArgumentError
        ""
      end

      # Two times in one second, neither further into it than the clock has been
      # read: which microsecond each got only says how often the clock had been read.
      def same_moment?(one, other)
        return true if one == other
        return false unless one.is_a?(String) && other.is_a?(String)

        first = Timeline.split(one)
        second = Timeline.split(other)
        return false unless first && second

        first[0] == second[0] && first[2] == second[2] && [first[1], second[1]].max <= @clock.peak
      end

      # A job waiting to be tried again, at a time that came out differently:
      # retry_on adds a random share (retry_jitter) to the time it waits.
      def jitter(shape, fields)
        return "" unless fields.include?("scheduled_at") && shape["executions"].to_i.positive?

        job = shape["job_class"].to_s.safe_constantize
        return "" unless job.respond_to?(:retry_jitter) && job.retry_jitter.to_f.positive?

        " — 다시 시도하려고 기다리는 작업입니다. retry_on은 기다리는 시간에 무작위 값을 더하고(retry_jitter = #{job.retry_jitter}), " \
          "그래서 예약 시각이 실행할 때마다 다릅니다. 테스트 환경에서 config.active_job.retry_jitter = 0 으로 두거나 " \
          "retry_on에 jitter: 0 을 주면 예약 시각이 정해져서 판정할 수 있습니다"
      end

      def relative(path)
        root = "#{Rails.root}/"
        path.to_s.start_with?(root) ? path.to_s.delete_prefix(root) : path.to_s
      end
  end
end
