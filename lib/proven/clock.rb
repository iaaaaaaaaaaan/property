# frozen_string_literal: true

module Proven
  # The clock the app sees while a proof runs.
  #
  # It stands at a whole second, the base, and moves on from there by one
  # microsecond every time somebody reads it: the n-th reading is the base plus n
  # microseconds. So no two readings give the same time and the later reading
  # gives the later time. A row written after another row is the newer one, as it
  # is in production - under a clock that stood still the two would be twins, and
  # code that picks "the latest" would be picking among equals.
  #
  # The base moves only when the proof says so (travel, travel_to) or when a job
  # is run that is due later, and it moves by whole seconds. The count of
  # readings never goes back and never jumps: after `travel 30.minutes` the clock
  # reads later than thirty minutes after anything it has read before, which is
  # what a real clock does.
  #
  # How many readings lie between two times means nothing, so the count is no
  # part of a state (see Timeline). A state keeps it only so that, back in that
  # state, the clock reads later than every time the state holds.
  #
  # The clock also knows which of the fractions in a state are its own: the ones
  # it has handed out since the state before (they lie +stride+ apart from where
  # it stood then), and the ones that were its own in that state. Any other
  # fraction was written down by somebody, however small it is.
  class Clock
    # Readings of the clock one run may take before the microseconds would run
    # into the next second.
    LIMIT = 900_000

    NONE = [].freeze

    # Where Active Support asks the clock on behalf of whoever called it:
    # Time.current, Date.current, Time.zone.now, 2.days.ago.
    # (Time.zone.today asks through the tzinfo gem.)
    HELPERS = %r{/active_support/(?:core_ext/(?:time|date|date_time|date_and_time|numeric|integer)/|duration|time_with_zone\.rb|values/time_zone\.rb)|/tzinfo/timezone\.rb\z}

    # While a proof file is read there is no world yet, and the real clock
    # answers. This listens at the doors for as long as the block runs and adds to
    # +lines+ the line of the proof class's body that was being read whenever the
    # clock was asked by the proof file or by the app's own code (a scope, say).
    # What a class of the app does while it is itself being loaded is not the
    # proof's doing, and is left out; so is a reading by anything else - the
    # logger stamps every line it writes, and a first query writes some.
    def self.overhear(file, lines)
      root = defined?(Rails.root) && Rails.root ? "#{Rails.root}/" : nil
      note = lambda do
        frames = caller_locations(2, 100)
        asked = frames.find { |frame| !HELPERS.match?(frame.absolute_path.to_s) }&.absolute_path or return
        return unless asked == file || (root && asked.start_with?(root) && !asked.start_with?("#{root}vendor/"))

        index = frames.index { |frame| frame.absolute_path == file && frame.label.to_s.start_with?("<class:") } or return
        return if frames.first(index).any? { |frame| frame.label.to_s.start_with?("<class:", "<module:", "<top ", "<main>") }

        lines << frames[index].lineno
      end
      doors = [[Time, :now], [Date, :today], [DateTime, :now]].map do |owner, name|
        original = :"__proven_heard_#{name}"
        owner.singleton_class.send(:alias_method, original, name)
        owner.define_singleton_method(name) do |*arguments, **options|
          note.call
          send(original, *arguments, **options)
        end
        [owner, name, original]
      end
      # (Time.new with nothing to say which time is Time.now.)
      Time.define_singleton_method(:new) do |*arguments, **options|
        note.call if arguments.empty? && (options.empty? || options.keys == [:in])
        super(*arguments, **options)
      end
      renewed = true
      yield
    ensure
      Time.singleton_class.send(:remove_method, :new) if renewed
      doors&.each do |owner, name, original|
        owner.singleton_class.send(:alias_method, name, original)
        owner.singleton_class.send(:remove_method, original)
      end
    end

    attr_reader :base, :count

    # The highest count the clock has stood at since it was made.
    attr_reader :peak

    # Microseconds from one reading to the next. Anything but 1 is for finding out
    # whether the app makes something of the distance between two readings.
    attr_accessor :stride

    # Where the app asked the operating system for the time of day
    # (Process.clock_gettime(Process::CLOCK_REALTIME)), if it did: "file:line".
    # That clock is not this one - nor the one Rails' travel_to moves - and what
    # was done with its answer did not happen in the world this clock keeps.
    attr_reader :wall

    # Microseconds the clock is ahead when it is started (see set). Anything but 0
    # is for finding out whether the app makes something of the digits of a
    # reading: every reading then ends in other digits than it otherwise would.
    attr_accessor :lead

    def initialize
      @stride = 1
      @lead = 0
      @originals = nil
      @base = 0
      @count = 0
      @peak = 0
      @since = 0
      @own = NONE
    end

    # Starts the clock in the second of +time+.
    def set(time)
      put([time.to_i, @lead])
    end

    # Where the clock stands, and what it knows of the state it stands in:
    # [base, count, since, own]; +put+ takes it back there.
    def reading
      [@base, @count, @since, @own].freeze
    end

    def put(reading)
      @base, @count, @since, @own = reading
      @since ||= @count
      @own ||= NONE
      @peak = @count if @count > @peak
      install unless @originals
    end

    # Moves the clock on by +microseconds+ that nobody read. Only to be done in a
    # state that has been taken stock of (see settle).
    def skip(microseconds)
      @count += microseconds
      @since = @count
      @peak = @count if @count > @peak
    end

    # Is +fraction+ (the microseconds of a time found in the state the world is in
    # now) one this clock gave out? It is if the clock handed it out since stock
    # was last taken, or if it was the clock's then.
    def own?(fraction)
      return true if fraction > @since && fraction <= @count && ((fraction - @since) % @stride).zero?

      @own.bsearch { |known| known >= fraction } == fraction
    end

    # True if nothing has been read since stock was last taken.
    def settled?
      @since == @count
    end

    # Takes stock: +own+ are the fractions of the state the world is in now that
    # are the clock's (in ascending order). What the clock hands out from here on
    # is told apart from them by where the clock stands now.
    def settle(own)
      @own = own
      @since = @count
    end

    # The time of the latest reading. Does not read the clock.
    def now
      at(@count)
    end

    # The time of the latest reading, for somebody who only stamps what they
    # write with it (see BYSTANDERS): the clock does not move on.
    def glance(zone = nil)
      zone ? Time.at(@base, @count, :usec, in: zone) : at(@count)
    end

    # Is the one who asks for the time at +frame+ only stamping a line with it?
    def bystander?(frame)
      frame && BYSTANDERS.match?(frame.path.to_s)
    end

    # Reads the clock. +zone+ is what Time.now(in: ...) takes.
    def tick(zone = nil)
      @count += @stride
      @peak = @count if @count > @peak
      if @count > LIMIT
        raise Unsupported,
          "한 실행 안에서 시계를 #{LIMIT.to_s.reverse.scan(/\d{1,3}/).join(",").reverse}번 넘게 읽었습니다. Proven의 시계는 읽을 때마다 1마이크로초씩 " \
          "흐르는데, 그렇게 흐른 시간이 1초에 닿으면 '같은 초 안에서의 순서'를 더는 지킬 수 없습니다."
      end
      zone ? Time.at(@base, @count, :usec, in: zone) : at(@count)
    end

    # Moves the clock into the second of +time+, forwards or backwards. (What a
    # Rails test's travel_to does: the fraction of the second is dropped.)
    def travel_to(time)
      @base = time.to_i
    end

    # Moves the clock so that the readings that follow come after +time+: into its
    # second if the clock has been read often enough for that, into the next
    # second otherwise. (The count of readings is not made to jump: that would put
    # a distance between two readings that no state remembers.)
    def pass(time)
      @base = time.to_i
      @base += 1 if (time.to_r % 1 * 1_000_000).ceil > @count
    end

    # False once somebody else has put a clock of their own in the place of this
    # one (travel_to and freeze_time of Rails called on some other object, Timecop).
    def intact?
      @originals.nil? || STUBBED.all? { |owner, name| owner.method(name) == @stubs[[owner, name]] }
    end

    def release
      return unless @originals

      @originals.each do |(owner, name), original|
        owner.singleton_class.send(:alias_method, name, original)
        owner.singleton_class.send(:remove_method, original)
      end
      Time.singleton_class.send(:remove_method, :new)
      @originals = nil
    end

    # (called by the door to the operating system's clock, see install)
    def asked_the_system(frame)
      path = frame&.absolute_path || frame&.path
      return if @wall || path.nil? || path.match?(WATCHERS)

      @wall = "#{path}:#{frame.lineno}"
    end

    private
      STUBBED = [[Time, :now], [Date, :today], [DateTime, :now]].freeze
      # The clocks of the operating system that tell the time of day.
      WALL = [
        (Process::CLOCK_REALTIME if defined?(Process::CLOCK_REALTIME)),
        (Process::CLOCK_REALTIME_COARSE if defined?(Process::CLOCK_REALTIME_COARSE)),
        (Process::CLOCK_TAI if defined?(Process::CLOCK_TAI)),
        :GETTIMEOFDAY_BASED_CLOCK_REALTIME, :TIME_BASED_CLOCK_REALTIME
      ].compact.freeze
      # Code that asks for the time of day only to compare it with the times of
      # files: Rails' check for changed files, a web server stamping its answer.
      WATCHERS = %r{/active_support/(?:evented_)?file_update_checker\.rb\z|/gems/puma-\d}
      # Code that asks for the time only to stamp what it writes: the logger (every
      # line), Rails' request log ("Started GET ... at ..."), and Active Support's
      # notifications, which time an event for whoever subscribed with a block.
      # How often they ask depends on the log level and on what a process happens
      # to do for the first time (the queries that read a table's columns are
      # logged, too), not on what the app does. If they moved the clock on, the
      # digits of the times the app writes would follow from that.
      # (Named by where they live, so that a logger.rb of the app's own is not one.)
      BYSTANDERS = %r{/(?:logger-[\d.]+/lib|lib/ruby/[\d.]+|lib/rails/rack)/logger\.rb\z|/lib/active_support/notifications/fanout\.rb\z}

      def at(count)
        Time.at(@base, count, :usec)
      end

      # The same three doors Rails' own travel_to closes, and Time.new without
      # arguments, which is Time.now by another name.
      def install
        clock = self
        @originals = {}
        @stubs = {}
        replace(Time, :now) do |**options|
          # (anything but in: is for the real method to refuse, as it always does)
          if !(options.empty? || options.keys == [:in]) then __proven_real_now(**options)
          elsif clock.bystander?(caller_locations(1, 1).first) then clock.glance(options[:in])
          else clock.tick(options[:in])
          end
        end
        replace(Date, :today) { jd(clock.now.to_date.jd) }
        replace(DateTime, :now) do
          time = clock.tick
          jd(time.to_date.jd, time.hour, time.min, time.sec + time.subsec, Rational(time.utc_offset, 86_400))
        end
        Time.define_singleton_method(:new) do |*arguments, **options|
          arguments.empty? && (options.empty? || options.keys == [:in]) ? clock.tick(options[:in]) : super(*arguments, **options)
        end
        # The operating system's clock answers as ever. That it was asked is noted.
        replace(Process, :clock_gettime) do |*arguments|
          clock.asked_the_system(caller_locations(1, 1).first) if WALL.include?(arguments.first)
          __proven_real_clock_gettime(*arguments)
        end
      end

      def replace(owner, name, &block)
        original = :"__proven_real_#{name}"
        owner.singleton_class.send(:alias_method, original, name)
        owner.define_singleton_method(name, &block)
        @originals[[owner, name]] = original
        @stubs[[owner, name]] = owner.method(name)
      end
  end
end
