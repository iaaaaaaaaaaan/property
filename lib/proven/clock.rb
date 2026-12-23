# frozen_string_literal: true

require "date"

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
    # proof's doing: where such a class (or an initializer) read the clock goes to
    # +loads+ instead ("app/models/book.rb:3"). It read the real clock, and keeps
    # what it read for as long as the process lives. A reading by anything else is
    # left out - the logger stamps every line it writes, and a first query writes
    # some. (+file+ is nil while the app boots.)
    #
    # What is read meanwhile may take hold of a door as it stands then - keep
    # Time.method(:now) in a constant, alias it, put a method of its own on top
    # (Timecop does, when it is loaded). Such a hold has to go on answering after
    # the block, and nothing that was put on top is taken away: the name the
    # listener calls stays for good, and the door is put back as it was only if
    # it is still ours. In a world, a hold answers what the door itself answers
    # there - Time.method(:now) and Time.now are one clock in the app, and are
    # one here.
    def self.overhear(file, lines, loads = [])
      root = "#{defined?(Rails.root) && Rails.root ? Rails.root : Dir.pwd}/"
      note = lambda do
        frames = caller_locations(2, 100)
        asked = frames.find { |frame| !HELPERS.match?(frame.absolute_path.to_s) }&.absolute_path or return
        return unless asked == file || (asked.start_with?(root) && !asked.start_with?("#{root}vendor/"))

        # The innermost body that is being read right now.
        body = frames.find { |frame| frame.label.to_s.start_with?("<class:", "<module:", "<top ", "<main>") } or return
        path = body.absolute_path.to_s
        if path == file
          lines << body.lineno if body.label.to_s.start_with?("<class:")
        elsif path.start_with?(root) && !path.start_with?("#{root}vendor/")
          loads << "#{path.delete_prefix(root)}:#{body.lineno}"
        end
      end
      hearing = true
      serial = (@heard = @heard.to_i + 1)
      doors = STUBBED.map do |owner, name|
        original = :"__proven_heard_#{name}_#{serial}"
        owner.singleton_class.send(:alias_method, original, name)
        owner.define_singleton_method(name) do |*arguments, **options|
          if hearing then note.call
          # (Only what the clock of a world answers itself is asked of it: anything
          # else it hands down, and would come back here.)
          elsif Clock.keeping && (owner == Time ? arguments.empty? && (options.empty? || options.keys == [:in]) : options.empty? && arguments.size <= 1)
            next public_send(name, *arguments, **options)
          end
          send(original, *arguments, **options)
        end
        [owner, name, original, owner.method(name)]
      end
      # (Time.new with nothing to say which time is Time.now.)
      Time.define_singleton_method(:new) do |*arguments, **options|
        if arguments.empty? && (options.empty? || options.keys == [:in])
          if hearing then note.call
          elsif Clock.keeping then next public_send(:new, **options)
          end
        end
        super(*arguments, **options)
      end
      renewed = Time.method(:new)
      yield
    ensure
      hearing = false
      Time.singleton_class.send(:remove_method, :new) if renewed && Time.method(:new) == renewed
      doors&.each do |owner, name, original, listener|
        owner.singleton_class.send(:alias_method, name, original) if owner.method(name) == listener
      end
    end

    class << self
      # The clock that stands at the doors of this process, if one does (see
      # install and release).
      attr_accessor :keeping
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

    # Where somebody rested for a part of a second, if anybody did, and for how
    # long: ["file:line", "0.5"] (see rest).
    attr_reader :nap

    # Where the app's own code asked the operating system how much time has gone
    # by (Process.clock_gettime(Process::CLOCK_MONOTONIC)), if it did. That clock
    # runs on while this one is moved, so the two disagree once time has been
    # made to pass (see travelled?).
    attr_reader :steady

    # Where the app's own code read the time of a file, if it did, and by which
    # method: ["file:line", "File.mtime"]. Files are stamped by the operating
    # system's clock.
    attr_reader :files

    # Where a class of the app read this clock while it was being loaded, in a
    # world in which time had passed by then (see overheard).
    attr_reader :stale

    # Where the app's own code ran another program, if it did, and which:
    # ["file:line", "date +%s"]. Another program sees the operating system's
    # clock and nothing of this one.
    attr_reader :program

    # The second the world began in. (Told by whoever knows it: a process that is
    # put into a state never starts the clock itself.)
    attr_writer :origin

    # Something to call that says whether a thread the running block started is
    # still at work (see company?).
    attr_writer :company

    def initialize
      @stride = 1
      @lead = 0
      @originals = nil
      @base = 0
      @count = 0
      @peak = 0
      @since = 0
      @own = NONE
      @origin = nil
      @travelled = false
      @worldly = false
      @bodies = 0
      @waited = 0
    end

    # Lets whole seconds pass that nobody in the world asked for: for whoever
    # wants to see what the app does when its steps lie seconds apart (see
    # Explorer#audit_seconds).
    def wait(seconds)
      @base += seconds
      @waited += seconds
    end

    # Starts the clock in the second of +time+.
    def set(time)
      @origin ||= time.to_i
      put([time.to_i, @lead])
    end

    # ---- time that passes in the world -------------------------------------------

    # Notes that time was made to pass in the world: by travel, by a job that was
    # due later, by resting.
    def went
      @travelled = true
    end

    # Has time been made to pass since this process began?
    def travelled?
      @travelled
    end

    # Set while a block of the proof runs. Only then is resting time that passes
    # in the world (see rest). (A class body that an exception cut short is
    # forgotten here, too.)
    def worldly=(running)
      @worldly = running
      @bodies = 0
    end

    # Is this a rest the clock takes over: one of the world's, for a time given?
    def rests?(arguments)
      @worldly && Thread.current == @home && arguments.size == 1 && arguments.first.respond_to?(:to_r) && arguments.first.to_r >= 0
    rescue StandardError
      false
    end

    # Is the block that rests waiting for a thread it started? Then the wait is
    # the app's way of letting that thread get on, and has to be a real one.
    def company?
      @company&.call ? true : false
    end

    # Time spent resting (sleep) passes on this clock and is not waited for: whole
    # seconds move the clock as travel does. What is left of a second cannot be
    # carried - the times within a second are told apart by their order alone -
    # and is noted: a world in which that happened did not run as the app would.
    # Returns what sleep returns.
    def rest(seconds, frame)
      whole, part = seconds.to_r.divmod(1)
      if whole.positive?
        @base += whole
        went
      end
      @nap ||= ["#{frame&.absolute_path || frame&.path}:#{frame&.lineno}", seconds.to_s] if part.positive?
      seconds.to_r.round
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
    #
    # (Where the clock stood when stock was taken is its own as well: a bystander
    # that looks before anybody has read is shown exactly that.)
    def own?(fraction)
      return true if fraction >= @since && fraction <= @count && ((fraction - @since) % @stride).zero?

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

    # The day it is, for Date.today. Does not move the clock.
    def today
      overheard if @bodies.positive?
      now.to_date
    end

    # (called where the clock is read) A class of the app is being loaded and
    # reads the clock. If time has passed in this world by now, the class keeps a
    # time it would not have read when the app started, and for good: which time
    # that is depends on when the class happened to be used first.
    def overheard
      return if @stale || @origin.nil? || @base - @waited == @origin

      frame = caller_locations(2, 80).find { |candidate| ours?(candidate.absolute_path || candidate.path) }
      @stale = "#{(frame.absolute_path || frame.path).delete_prefix(@root.to_s)}:#{frame.lineno}" if frame
    end

    # Is the file at +path+ part of the app (and not of a gem it has vendored)?
    # A proof file is, wherever it lies.
    def ours?(path)
      return false unless path

      (@root && path.start_with?(@root) && !path.start_with?("#{@root}vendor/")) || Proven.proof_file?(path)
    end

    # Reads the clock. +zone+ is what Time.now(in: ...) takes.
    def tick(zone = nil)
      overheard if @bodies.positive?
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

    # What somebody else has done to the clock, if anything: :replaced when they
    # put a clock of their own in the place of this one (travel_to and freeze_time
    # of Rails called on some other object), :moved when a clock that stood at the
    # door before this one no longer tells the operating system's time. Timecop
    # keeps such a clock there from the day it is loaded, and stops or moves it
    # without touching a door: the app would not see that, for the app sees this
    # clock.
    def disturbed
      return if @originals.nil?
      return :replaced unless STUBBED.all? { |owner, name| owner.method(name) == @stubs[[owner, name]] }

      :moved unless on_time?
    end

    def release
      return unless @originals

      Clock.keeping = nil if Clock.keeping.equal?(self)
      @originals.each do |(owner, name), original|
        owner.singleton_class.send(:alias_method, name, original)
        owner.singleton_class.send(:remove_method, original)
      end
      @listened.each do |owner, name, original|
        owner.send(:alias_method, name, original)
        owner.send(:remove_method, original)
        owner.send(:private, name) if owner == Kernel || name == :initialize
      end
      @watching&.disable
      Time.singleton_class.send(:remove_method, :new)
      @originals = nil
    end

    # (called by the door to the operating system's clock, see install)
    def asked_the_system(frame)
      path = frame&.absolute_path || frame&.path
      return if @wall || path.nil? || path.match?(WATCHERS)

      @wall = "#{path}:#{frame.lineno}"
    end

    # (called by the same door, for the clocks that only say how much time has
    # gone by) Only the app's own code is noted: gems time what they do all day.
    def timed(frame)
      path = frame&.absolute_path || frame&.path
      @steady ||= "#{path}:#{frame.lineno}" if ours?(path)
    end

    # (called by the doors to the times of files) Again only the app's own code:
    # Rails and the gems look at files' times to see whether they have changed.
    def read_a_file(frame, method)
      path = frame&.absolute_path || frame&.path
      @files ||= ["#{path}:#{frame.lineno}", method] if ours?(path)
    end

    # (called by the doors through which another program is run) Only the app's
    # own code is noted, as with the clocks above: +frames+ are the callers, the
    # nearest first, and the one that counts is the first that is not Ruby's own
    # library handing the command on (Open3). +words+ is what was to be run.
    def ran_a_program(frames, words)
      frame = frames.find { |candidate| !(candidate.absolute_path || candidate.path).to_s.match?(HANDED_ON) }
      path = frame&.absolute_path || frame&.path
      return unless ours?(path)

      @program ||= ["#{path}:#{frame.lineno}", words.flatten.grep(String).join(" ").gsub(/\s+/, " ").strip[0, 80]]
    end

    # The operating system's clock, by a door that nobody has had the chance to
    # put anything on: taken when this file was read, before the app was.
    SYSTEM = Process.method(:clock_gettime)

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
      # The clocks of the operating system that say how much time has gone by.
      STEADY = %i[
        CLOCK_MONOTONIC CLOCK_MONOTONIC_RAW CLOCK_MONOTONIC_COARSE CLOCK_MONOTONIC_FAST CLOCK_MONOTONIC_PRECISE
        CLOCK_BOOTTIME CLOCK_UPTIME CLOCK_UPTIME_RAW CLOCK_UPTIME_FAST CLOCK_UPTIME_PRECISE
      ].filter_map { |name| Process.const_get(name) if Process.const_defined?(name) }.push(
        :TIMES_BASED_CLOCK_MONOTONIC, :MACH_ABSOLUTE_TIME_BASED_CLOCK_MONOTONIC
      ).freeze
      # The methods that tell the time of a file.
      FILE_TIMES = %i[mtime atime ctime birthtime].freeze
      # Ruby's own library for running programs, which runs them on behalf of
      # whoever called it.
      HANDED_ON = %r{\A<internal:|/open3(?:/[^/]+)?\.rb\z}
      # Code that asks for the time only to stamp what it writes: the logger (every
      # line) and Rails' request log ("Started GET ... at ..."). How often they ask
      # depends on the log level and on what a process happens to do for the first
      # time (the queries that read a table's columns are logged, too), not on
      # what the app does. If they moved the clock on, the digits of the times the
      # app writes would follow from that.
      # (Named by where they live, so that a logger.rb of the app's own is not one.)
      #
      # Active Support's notifications are no bystanders: the times they take for an
      # event are handed to whoever subscribed with a block that asks for them, and
      # that is the app (or a gem) - which may well write them down. An event is
      # later than what happened before it, like everything else.
      BYSTANDERS = %r{/(?:logger-[\d.]+/lib|lib/ruby/[\d.]+|lib/rails/rack)/logger\.rb\z}

      def at(count)
        Time.at(@base, count, :usec)
      end

      # Does what stood at the door of Time.now before this clock still tell the
      # operating system's time (to the second)? (A hold on the door answers for
      # itself while it is asked: see overhear.)
      def on_time?
        keeping = Clock.keeping
        Clock.keeping = nil
        (Time.__proven_real_now.to_r - Rational(SYSTEM.call(Process::CLOCK_REALTIME, :nanosecond), 1_000_000_000)).abs < 1
      ensure
        Clock.keeping = keeping
      end

      # The same three doors Rails' own travel_to closes, and Time.new without
      # arguments, which is Time.now by another name.
      def install
        clock = self
        @originals = {}
        @stubs = {}
        @listened = []
        @home = Thread.current
        @root = defined?(Rails.root) && Rails.root ? "#{Rails.root}/" : nil
        replace(Time, :now) do |**options|
          # (anything but in: is for the real method to refuse, as it always does)
          next __proven_real_now(**options) unless options.empty? || options.keys == [:in]

          time = clock.bystander?(caller_locations(1, 1).first) ? clock.glance(options[:in]) : clock.tick(options[:in])
          # A class of the app's own that is a Time (class Stamp < Time) is given one
          # of its own, as Ruby gives it: the same moment, in the same zone.
          equal?(::Time) ? time : at(time)
        end
        # (Both take the day the calendar was reformed, as ever: Date.today(Date::GREGORIAN).)
        replace(Date, :today) { |start = Date::ITALY| jd(clock.today.jd, start) }
        replace(DateTime, :now) do |start = Date::ITALY|
          time = clock.tick
          jd(time.to_date.jd, time.hour, time.min, time.sec + time.subsec, Rational(time.utc_offset, 86_400), start)
        end
        Time.define_singleton_method(:new) do |*arguments, **options|
          equal?(::Time) && arguments.empty? && (options.empty? || options.keys == [:in]) ? clock.tick(options[:in]) : super(*arguments, **options)
        end
        # Whatever else makes a Time without saying which - a class of the app's own
        # (class Stamp < Time; Stamp.new), on the way through an initialize of its own
        # or not - ends in Time's initialize, which fills the object straight from the
        # operating system's clock. It is filled with this clock's time instead, the
        # way Time.at would fill it: the moment, then the zone.
        listen(Time, :initialize) do |*arguments, **options|
          # (what is said besides - a time, or something to refuse - is as ever)
          next __proven_real_initialize(*arguments, **options) unless arguments.empty? && (options.keys - %i[in precision]).empty?

          moment = clock.tick.getutc
          __proven_real_initialize(moment.year, moment.month, moment.day, moment.hour, moment.min, moment.sec + moment.subsec, in: "UTC")
          options[:in] ? localtime(options[:in]) : localtime
        end
        Time.send(:private, :initialize, :__proven_real_initialize)
        # The operating system's clock answers as ever. That it was asked is noted.
        replace(Process, :clock_gettime) do |*arguments|
          if WALL.include?(arguments.first) then clock.asked_the_system(caller_locations(1, 1).first)
          elsif STEADY.include?(arguments.first) then clock.timed(caller_locations(1, 1).first)
          end
          __proven_real_clock_gettime(*arguments)
        end
        # So do the times of files.
        FILE_TIMES.each do |name|
          if File.respond_to?(name)
            replace(File, name) do |*arguments|
              clock.read_a_file(caller_locations(1, 1).first, "File.#{name}")
              send(:"__proven_real_#{name}", *arguments)
            end
          end
          [File, File::Stat].each do |owner|
            next unless owner.method_defined?(name)

            listen(owner, name) do |*arguments|
              clock.read_a_file(caller_locations(1, 1).first, "#{owner}##{name}")
              send(:"__proven_real_#{name}", *arguments)
            end
          end
        end
        # Resting is time, too (see rest).
        resting = lambda do |*arguments|
          next __proven_real_sleep(*arguments) unless clock.rests?(arguments)

          __proven_real_sleep(*arguments) if clock.company?
          clock.rest(arguments.first, caller_locations(1, 1).first)
        end
        replace(Kernel, :sleep, &resting)
        listen(Kernel, :sleep, &resting)
        Kernel.send(:private, :sleep, :__proven_real_sleep)
        # Another program is run as ever. That it was run is noted: the time it
        # reads is not this clock's (`date +%s`), and what it does nobody here sees.
        %i[system spawn].each do |name|
          running = lambda do |*arguments, **options, &block|
            clock.ran_a_program(caller_locations(1, 10), arguments.reject { |argument| argument.is_a?(Hash) })
            send(:"__proven_real_#{name}", *arguments, **options, &block)
          end
          replace(Kernel, name, &running)
          listen(Kernel, name, &running)
          Kernel.send(:private, name, :"__proven_real_#{name}")
        end
        listen(Kernel, :`) do |command|
          clock.ran_a_program(caller_locations(1, 10), [command])
          send(:"__proven_real_`", command)
        end
        Kernel.send(:private, :`, :"__proven_real_`")
        replace(Process, :spawn) do |*arguments, **options, &block|
          clock.ran_a_program(caller_locations(1, 10), arguments.reject { |argument| argument.is_a?(Hash) })
          __proven_real_spawn(*arguments, **options, &block)
        end
        replace(IO, :popen) do |*arguments, **options, &block|
          clock.ran_a_program(caller_locations(1, 10), [arguments.find { |argument| argument.is_a?(String) || argument.is_a?(Array) }].compact)
          __proven_real_popen(*arguments, **options, &block)
        end
        # A class of the app that is being loaded: its body, and what the body calls.
        @bodies = 0
        @watching = TracePoint.new(:class, :end) do |trace|
          next unless ours?(trace.path.to_s)

          if trace.event == :class then @bodies += 1
          elsif @bodies.positive? then @bodies -= 1
          end
        end
        @watching.enable
        Clock.keeping = self
      end

      # Puts a method of our own in the place of an instance method of +owner+; the
      # method that was there stays, under another name.
      def listen(owner, name, &block)
        original = :"__proven_real_#{name}"
        owner.send(:alias_method, original, name)
        owner.send(:define_method, name, &block)
        @listened << [owner, name, original]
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
