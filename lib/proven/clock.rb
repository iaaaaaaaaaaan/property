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
  class Clock
    # Readings of the clock one run may take before the microseconds would run
    # into the next second.
    LIMIT = 900_000

    attr_reader :base, :count

    # The highest count the clock has stood at since it was made.
    attr_reader :peak

    # Microseconds from one reading to the next. Anything but 1 is for finding out
    # whether the app makes something of the distance between two readings.
    attr_accessor :stride

    def initialize
      @stride = 1
      @originals = nil
      @base = 0
      @count = 0
      @peak = 0
    end

    # Starts the clock in the second of +time+.
    def set(time)
      put([time.to_i, 0])
    end

    # Where the clock stands, [base, count]; +put+ takes it back there.
    def reading
      [@base, @count].freeze
    end

    def put(reading)
      @base, @count = reading
      @peak = @count if @count > @peak
      install unless @originals
    end

    # The time of the latest reading. Does not read the clock.
    def now
      at(@count)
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

    private
      STUBBED = [[Time, :now], [Date, :today], [DateTime, :now]].freeze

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
          options.empty? || options.keys == [:in] ? clock.tick(options[:in]) : __proven_real_now(**options)
        end
        replace(Date, :today) { jd(clock.now.to_date.jd) }
        replace(DateTime, :now) do
          time = clock.tick
          jd(time.to_date.jd, time.hour, time.min, time.sec + time.subsec, Rational(time.utc_offset, 86_400))
        end
        Time.define_singleton_method(:new) do |*arguments, **options|
          arguments.empty? && (options.empty? || options.keys == [:in]) ? clock.tick(options[:in]) : super(*arguments, **options)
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
