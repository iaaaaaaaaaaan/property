# frozen_string_literal: true

require "date"
require "timeout"
require "rbconfig"
require "proven/doors"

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

    # The gems Rails is made of.
    FRAMEWORK = %w[
      activesupport activemodel activerecord actionview actionpack activejob actionmailer actioncable activestorage
      actionmailbox actiontext railties
    ].freeze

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
    # The doors themselves are not touched: they stand where they stood before the
    # app was booted (see stand). Whoever has taken hold of one - kept
    # Time.method(:now) in a constant or in the configuration, aliased it, put a
    # method of its own on top - is heard through it whenever somebody listens,
    # now or later, and gets in a world what the door answers there:
    # Time.method(:now) and Time.now are one clock in the app, and are one here.
    def self.overhear(file, lines, loads = [])
      stand
      before = @hearing
      @hearing = Ear.new(file, lines, loads)
      yield
    ensure
      @hearing = before
    end

    class << self
      # The clock that stands in the world this process is in, if one does (see
      # install and release).
      attr_accessor :keeping

      # Who is asked at the doors: the one who listens while the app boots or a
      # proof file is read (see overhear), or else the clock of the world. nil when
      # nobody minds - a door then only calls Ruby's own method.
      def minder
        @hearing || @keeping
      end

      # Is +number+ the time it is - counted since 1970 in seconds, milliseconds,
      # microseconds or nanoseconds, give or take Timeline::HORIZON (which is more
      # than a process id added to a time, or mixed into it, changes)? Asked of
      # what a generator is given for a seed: such a seed is another one every
      # second.
      def reading?(number)
        return false unless number.is_a?(::Integer) || number.is_a?(::Rational) || (number.is_a?(::Float) && number.finite?)

        now = @keeping ? @keeping.now.to_r : SYSTEM.call(::Process::CLOCK_REALTIME).to_r
        [1, 1_000, 1_000_000, 1_000_000_000].any? { |unit| (number - now * unit).abs <= Timeline::HORIZON * unit }
      end

      # Rails' event reporter (Rails.event, from Rails 8.1 on) stamps every event
      # it hands on with the operating system's time of day. Whom does the stamp
      # that is being taken at +frame+ reach, besides the framework's own log
      # subscribers - which write a line to the log and make nothing of the stamp?
      # Nobody (nil): then the reading is of the logger's kind - how often it
      # happens follows from the log level, and what was read reaches nothing of
      # the app. Anybody else - the app's own subscriber, a gem's, a log
      # subscriber of the framework's that somebody has put a method of their own
      # into - is code that may well keep the stamp, and the reading is noted like
      # every other one (see asked_the_system); who it is is said: [kind, name,
      # place], the kind being :subscriber, :patched (a log subscriber of the
      # framework's with somebody else's method in it), :filter (the block a
      # subscriber was registered with) or :unknown.
      #
      # Who is handed this event is asked of the reporter at work (see
      # watch_reporters): those its filters have chosen for the event, where the
      # reporter chooses before it stamps (Rails 8.2: they are in its hands by
      # then); everyone subscribed to it, and every filter, where it stamps first
      # and hands the stamped event to the filters (Rails 8.1). Where the
      # reporter at work is not known - the stamp is not taken where an event is
      # handed on, or it was not being followed yet - everyone subscribed to any
      # reporter there is counts.
      def stamped_for(frame)
        return UNKNOWN unless defined?(::ActiveSupport::EventReporter)

        watch_reporters
        reporter, binding = Thread.current[:proven_reporters]&.last
        return @reporters.filter_map { |known| subscribed_besides(known) }.first unless reporter && frame.base_label == "notify"
        return subscribed_besides(reporter) unless binding.local_variable_defined?(:subscribers)

        chosen = binding.local_variable_get(:subscribers)
        return UNKNOWN unless chosen.is_a?(Array)

        chosen.filter_map { |subscriber| somebody_elses(subscriber) }.first
      end

      # Follows the event reporters from here on (once per process): which ones
      # there are, and which one is handing on an event right now - in every
      # fiber, the reporters that are in the middle of it, the innermost last,
      # each with the frame it is doing it in (the frame says whom the event has
      # been chosen for). Followed by tracing the one method that hands an event
      # on, not by a door there: the method looks at who called it, and a door
      # would stand in between.
      def watch_reporters
        return if @reporters

        @reporters = ObjectSpace.each_object(::ActiveSupport::EventReporter).to_a
        Doors.stand(::ActiveSupport::EventReporter, :initialize, "::Proven::Clock.reporter(self)")
        notify = ::ActiveSupport::EventReporter.instance_method(:notify)
        notify = notify.super_method while notify && !notify.source_location&.first.to_s.match?(REPORTER)
        return unless notify

        @following = TracePoint.new(:call, :return) do |trace|
          at_work = (Thread.current[:proven_reporters] ||= [])
          trace.event == :call ? at_work.push([trace.self, trace.binding]) : at_work.pop
        end
        @following.enable(target: notify)
      end

      # (called at the door of every event reporter that is made)
      def reporter(made)
        @reporters << made if @reporters && @reporters.none? { |known| known.equal?(made) }
      end

      # The first of those subscribed to +reporter+ - a subscriber, or the filter
      # it was registered with - that is not the framework's own; nil if there is
      # none.
      def subscribed_besides(reporter)
        entries = reporter.instance_variable_get(:@subscribers)
        return UNKNOWN unless entries.is_a?(Array)

        entries.filter_map do |entry|
          next UNKNOWN unless entry.is_a?(Hash)

          somebody_elses(entry[:subscriber]) ||
            (entry[:filter] && !frameworks_own?(entry[:filter]) ? [:filter, nil, place(entry[:filter])].freeze : nil)
        end.first
      end

      # What to call +subscriber+ if it is not one of the framework's own log
      # subscribers, untouched (nil if it is): its class, and where its emit is -
      # or, in a log subscriber of the framework's, the method that is not the
      # framework's.
      def somebody_elses(subscriber)
        return nil if frameworks_logger?(subscriber)

        klass = subscriber.class
        name = klass.name || klass.inspect
        foreign = @foreign && @foreign[klass]
        return [:patched, name, foreign].freeze if foreign || (@witnessed && @witnessed[subscriber] == false)

        [:subscriber, name, (place(subscriber.method(:emit)) if subscriber.respond_to?(:emit))].freeze
      rescue NameError, ArgumentError
        UNKNOWN
      end

      # Where +code+ (a block, a method) was written: "file:line".
      def place(code)
        code.respond_to?(:source_location) && code.source_location ? code.source_location.join(":") : nil
      end

      # Is +subscriber+ one of the log subscribers Rails itself comes with: one
      # of the reporter's log subscribers (ActiveRecord::LogSubscriber and the
      # like), with nothing of anyone else's in it - the class written in one of
      # the framework's own gems, and so every method an event passes through on
      # its way (the class's own, and those of whatever it inherits from, includes
      # or has had put in front of it, down to where every object's begin; and
      # none that this one object has for itself)?
      #
      # A method can be put into a class at any moment. Every time this is asked
      # the class's ancestors are looked at again; its methods, one by one, when
      # the class is first seen or its ancestors have changed - and once more
      # whenever what the clock has noted is read (see altered_logger).
      def frameworks_logger?(subscriber)
        klass = subscriber.class
        return false unless defined?(::ActiveSupport::EventReporter::LogSubscriber) && klass <= ::ActiveSupport::EventReporter::LogSubscriber

        @loggers ||= {}.compare_by_identity
        @foreign ||= {}.compare_by_identity
        @witnessed ||= {}.compare_by_identity
        ancestors = klass.ancestors
        known = @loggers[klass]
        unless known && known.first == ancestors
          methods = methods_of(klass)
          written = klass.name && Object.const_source_location(klass.name)
          foreign = methods.find { |_ancestor, _name, location| !frameworks_file?(location&.first) }
          @foreign[klass] = foreign && (foreign.last ? foreign.last.join(":") : "#{foreign[0]}##{foreign[1]}")
          known = @loggers[klass] = [ancestors, methods, frameworks_file?(written&.first) && foreign.nil?]
        end
        return false unless known.last

        @witnessed[subscriber] = plain?(subscriber) unless @witnessed.key?(subscriber)
        @witnessed[subscriber]
      rescue NameError, ArgumentError
        false
      end

      # Every method an object of +klass+ has from its class - the class's own,
      # public or not, and those of everything it inherits from, includes or has
      # had put in front of it, down to where every object's begin - with where it
      # was written: [[owner, name, [file, line]], ...].
      def methods_of(klass)
        klass.ancestors.take_while { |ancestor| ancestor != ::Object }.flat_map do |ancestor|
          (ancestor.instance_methods(false) + ancestor.private_instance_methods(false)).map do |name|
            [ancestor, name, ancestor.instance_method(name).source_location]
          end
        end
      end

      # Has +object+ nothing but what its class gives it: no method of its own, no
      # module it was extended with?
      def plain?(object)
        own = object.singleton_class
        own.ancestors.first.equal?(own) && own.ancestors[1].equal?(object.class.ancestors.first) &&
          own.instance_methods(false).empty? && own.private_instance_methods(false).empty?
      end

      # (asked whenever what the clock has noted is read) A log subscriber of the
      # framework's that events were let through to as such, and that has
      # somebody else's method in it now - put into its class since, or into the
      # object itself: [kind, name, place] as stamped_for says it; nil if there is
      # none. (Its methods are gone through one by one here; while events are
      # handed on, only its ancestors are looked at.)
      def altered_logger
        return nil unless @loggers

        @loggers.each do |klass, known|
          next unless known.last

          known[1] = methods_of(klass)
          foreign = known[1].find { |_ancestor, _name, location| !frameworks_file?(location&.first) }
          next unless foreign

          known[2] = false
          @foreign[klass] = foreign.last ? foreign.last.join(":") : "#{foreign[0]}##{foreign[1]}"
          return [:patched, klass.name || klass.inspect, @foreign[klass]].freeze
        end
        @witnessed.each do |subscriber, plain|
          next unless plain && !plain?(subscriber)

          @witnessed[subscriber] = false
          return [:patched, subscriber.class.name || subscriber.class.inspect, nil].freeze
        end
        nil
      rescue NameError, ArgumentError
        UNKNOWN
      end

      # Is +filter+ (what a subscriber was registered with, to choose its events)
      # the framework's own?
      def frameworks_own?(filter)
        filter.is_a?(Proc) && frameworks_file?(filter.source_location&.first)
      end

      # Is the file at +path+ part of one of the gems Rails is made of?
      def frameworks_file?(path)
        return false unless path

        homes = (@framework ||= FRAMEWORK.filter_map { |name| Gem.loaded_specs[name]&.full_gem_path }.map { |home| "#{home}/" })
        full = File.expand_path(path)
        homes.any? { |home| full.start_with?(home) }
      end

      # Puts the doors up (see Doors): once per process, before the app is booted
      # (see CLI#boot), so that whatever the app puts on its clock it puts on top
      # of them.
      #
      # A door asks whoever minds (see minder) and, unless that one answers in its
      # place, lets Ruby's method answer as ever.
      def stand
        return late if @stood

        @stood = true
        # The same three doors Rails' own travel_to closes.
        Doors.stand(Time.singleton_class, :now, door(:at_now, "now"))
        Doors.stand(Date.singleton_class, :today, door(:at_today, "today"))
        Doors.stand(DateTime.singleton_class, :now, door(:at_datetime, "now"))
        # Time.new without arguments is Time.now by another name. It ends, like
        # everything else that makes a Time without saying which, in Time's
        # initialize.
        Doors.stand(Time, :initialize, door(:at_new, "initialize"))
        # The operating system's clock, and the times of files.
        [Process.singleton_class, Process].each { |owner| Doors.stand(owner, :clock_gettime, door(:at_clock_gettime, "clock_gettime")) }
        FILE_TIMES.each do |name|
          Doors.stand(File.singleton_class, name, door(:at_file_time, "File.#{name}")) if File.respond_to?(name)
          [File, File::Stat].each do |owner|
            Doors.stand(owner, name, door(:at_file_time, "#{owner}##{name}")) if owner.method_defined?(name)
          end
        end
        # Resting, and the ways Ruby has of running another program (the ones of
        # Kernel can be called both ways: system(...) and Kernel.system(...)).
        [Kernel, Kernel.singleton_class].each do |owner|
          Doors.stand(owner, :sleep, door(:at_sleep, "sleep"))
          %i[system spawn `].each { |name| Doors.stand(owner, name, door(:at_program, name.to_s)) }
          Doors.stand(owner, :open, door(:at_pipe, "open"))
        end
        # A limit on how long something may take (Timeout.timeout { ... }): it is
        # measured by the operating system's clock, on a thread of Timeout's own.
        Doors.stand(Timeout.singleton_class, :timeout, door(:at_timeout, "timeout"))
        Doors.stand(Process.singleton_class, :spawn, door(:at_program, "spawn"))
        Doors.stand(IO.singleton_class, :popen, door(:at_program, "popen"))
        PIPED.each do |name|
          # (Without a block IO.foreach gives an enumerator, which carries the name of
          # the method that made it: made here, it carries the name it always had.)
          enumerated = name == :foreach ? "return to_enum(:foreach, *arguments, **options) unless block\n" : ""
          Doors.stand(IO.singleton_class, name, enumerated + door(:at_pipe, name.to_s))
        end
        # Where Ruby says that it forks: fork, Process.fork, IO.popen("-").
        Doors.stand(Process.singleton_class, :_fork, door(:at_fork, "fork")) if Process.respond_to?(:_fork)
        # A terminal of its own for another program is part of Ruby, though only
        # read when asked for. Read here, its doors too stand below whatever the
        # app does with it.
        begin
          require "pty"
        rescue LoadError
          nil
        end
        late
      end

      private
        # The doors of what may be there only later (where pty could not be read
        # before the app): put up as soon as it is seen to be there - whenever
        # somebody begins to listen, whenever a world begins.
        def late
          return if @late || !defined?(::PTY)

          @late = true
          [::PTY.singleton_class, ::PTY].each do |owner|
            %i[spawn getpty].each { |name| Doors.stand(owner, name, door(:at_program, name.to_s)) if owner.method_defined?(name) || owner.private_method_defined?(name) }
          end
        end

        # What a door of the clock does on the way (see Doors.stand).
        def door(asked, name)
          <<~RUBY
            if (minder = ::Proven::Clock.minder)
              answer = minder.#{asked}(#{name.inspect}, self, arguments, options, block)
              return answer unless ::Proven::Doors::PASS.equal?(answer)
            end
          RUBY
        end
    end

    # The one who listens at the doors while there is no world (see overhear).
    # Only the clock is listened to then; every other door is passed as ever.
    class Ear
      def initialize(file, lines, loads)
        @file = file
        @lines = lines
        @loads = loads
        @root = "#{defined?(Rails.root) && Rails.root ? Rails.root : Dir.pwd}/"
        @vendor = "#{@root}vendor/"
      end

      def at_now(name, _receiver, arguments, options, _block)
        note(name) if arguments.empty? && (options.empty? || options.keys == [:in])
        Doors::PASS
      end

      def at_today(name, _receiver, arguments, options, _block)
        note(name) if options.empty? && arguments.size <= 1
        Doors::PASS
      end
      alias at_datetime at_today

      # (Time.new with nothing to say which time is Time.now.)
      def at_new(name, _receiver, arguments, options, _block)
        note(name) if arguments.empty? && (options.keys - %i[in precision]).empty?
        Doors::PASS
      end

      def unheard(*)
        Doors::PASS
      end
      %i[at_clock_gettime at_file_time at_sleep at_timeout at_program at_pipe at_fork].each { |door| alias_method door, :unheard }

      private
        def note(name)
          frames = caller_locations(3, 100)
          asked = frames.find { |frame| !passing?(frame, name) }&.absolute_path or return
          return unless asked == @file || ours?(asked)

          # The innermost body that is being read right now.
          body = frames.find { |frame| frame.label.to_s.start_with?("<class:", "<module:", "<top ", "<main>") } or return
          path = body.absolute_path.to_s
          if path == @file
            @lines << body.lineno if body.label.to_s.start_with?("<class:")
          elsif ours?(path)
            @loads << "#{path.delete_prefix(@root)}:#{body.lineno}"
          end
        end

        # Is the method at +frame+ asking on behalf of whoever called it: Active
        # Support's Time.current, a method a gem has put on the door (Timecop's)?
        def passing?(frame, name)
          path = frame.absolute_path.to_s
          HELPERS.match?(path) || (path != @file && !ours?(path) && Doors.handing_on?(frame, name))
        end

        def ours?(path)
          path.start_with?(@root) && !path.start_with?(@vendor)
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
    #
    # Read after the events it is about. A stamp Rails' event reporter handed to
    # one of the framework's own log subscribers was let through; if that
    # subscriber has had a method put into it since, it may not have been the
    # framework's own then either, and the stamp counts after all.
    def wall
      if @wall.nil? && @stamped && (@reached = Clock.altered_logger)
        @wall = @stamped.join(":")
      end
      @wall
    end

    # Where it was Rails' event reporter stamping an event: who was handed the
    # stamp besides the framework's own log subscribers (see Clock.stamped_for).
    attr_reader :reached

    # Where an id was made that carries the time it was made at (uuid_v7), if one
    # was: the place in Ruby's library that asked for the time.
    attr_reader :ids

    # Do such ids carry the time this clock shows when they are made - to the
    # millisecond, or finer if they ask for it, as they do in the app - or the
    # second the world is in and nothing else? (See stamp.)
    attr_accessor :moving

    # Microseconds the clock is ahead when it is started (see set). Anything but 0
    # is for finding out whether the app makes something of the digits of a
    # reading: every reading then ends in other digits than it otherwise would.
    attr_accessor :lead

    # Where somebody rested for a part of a second, if anybody did, for how long,
    # and whether that was a rest cut short: ["file:line", "0.5", false] (see rest).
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

    # Where the app's own code ran another program, if it did, and which - or
    # where it forked: ["file:line", "date +%s", :program], ["file:line", "", :fork].
    # Another program sees the operating system's clock and nothing of this one.
    attr_reader :program

    # The second the world began in. (Told by whoever knows it: a process that is
    # put into a state never starts the clock itself.)
    attr_writer :origin

    # The second the search's world began in: a run that is begun later, to see
    # what another second makes of it, has another origin and the same dawn.
    attr_writer :dawn

    # Something to call that says whether a thread the running block started is
    # still at work (see company?).
    attr_writer :company

    # Who is first where a rest ends in the very second in which a limit runs out
    # (see at_timeout): :limit - the rest is cut - or :sleeper - it ends, and the
    # limit runs out at whatever comes next. In the app it is one or the other from
    # one run to the next.
    attr_accessor :ties

    # Where that was decided, if it ever was in this process: "file:line".
    attr_reader :tied

    # Where the time something really took got in the way of a limit, if it did,
    # and how: ["file:line", :work] (see at_timeout).
    attr_reader :race

    def initialize
      @stride = 1
      @lead = 0
      @installed = false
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
      @marks = 0
      @moving = false
      @limits = []
      @ties = :limit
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
    # Returns what sleep returns. (+cut+: the rest was a real one that was cut
    # short, and +seconds+ is how long it had lasted by then.)
    def rest(seconds, frame, cut: false)
      whole, part = seconds.to_r.divmod(1)
      if whole.positive?
        @base += whole
        went
      end
      @nap ||= ["#{frame&.absolute_path || frame&.path}:#{frame&.lineno}", seconds.to_s, cut] if part.positive?
      seconds.to_r.round
    end

    # Where the clock stands, and what it knows of the state it stands in:
    # [base, count, since, own, waited, marks]; +put+ takes it back there. (How
    # many of its seconds were waited belongs to where it stands: a walk that
    # goes back to a state it left is back before the seconds it waited after
    # it. So does how many ids were told the second alone on the way - see stamp.)
    def reading
      [@base, @count, @since, @own, @waited, @marks].freeze
    end

    def put(reading)
      @base, @count, @since, @own, waited, marks = reading
      @waited = waited || 0
      @marks = marks || 0
      @since ||= @count
      @own ||= NONE
      crest
      install unless @installed
    end

    # Moves the clock on by +microseconds+ that nobody read. Only to be done in a
    # state that has been taken stock of (see settle).
    def skip(microseconds)
      @count += microseconds
      @since = @count
      crest
    end

    # (The peak is how often the clock has been read on one path, at the most -
    # and an id that was told the second alone counts as a reading: where ids
    # are told the clock's time, each of them is one.)
    def crest
      @peak = @count + @marks if @count + @marks > @peak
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
      crest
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

    # What somebody else has done to the clock, if anything. Asked after a block
    # has run: the doors are asked from the top - through whatever the app, a gem
    # or the block has put on them - without moving the clock. If the time that
    # comes out is no longer this clock's (to the second), somebody keeps another
    # one there. :replaced when a method has been put on a door since the world
    # began (travel_to and freeze_time of Rails, called on some other object, and
    # not taken back). :moved when one that was on the door all along holds time
    # still or has moved it (Timecop does that, without touching a door).
    #
    # What a block puts on the clock and takes off again before it ends
    # (Timecop.travel(...) { ... }) is not found here, and need not be: while it
    # was there the app read the time through it, on top of this clock, exactly as
    # it does when a test of the app's is written that way.
    def disturbed
      return unless Clock.keeping.equal?(self)

      faces = facing
      if on_time?
        @faces = faces
        return nil
      end
      faces == @faces ? :moved : :replaced
    end

    # Takes the clock out of the world. The doors stay where they are, and answer
    # as Ruby does from here on.
    def release
      return unless @installed

      Clock.keeping = nil if Clock.keeping.equal?(self)
      @watching&.disable
      @installed = false
    end

    # ---- at the doors ---------------------------------------------------------
    #
    # Called by the doors (see Clock.stand) while this clock keeps a world, with
    # the door's name, the receiver, and what the method was called with.
    # Doors::PASS means: not this clock's to answer - Ruby's own method answers.

    # Time.now. (Anything but in: is for Ruby's method to refuse, as it always
    # does.)
    def at_now(name, receiver, arguments, options, _block)
      return Doors::PASS unless arguments.empty? && (options.empty? || options.keys == [:in])
      return probed(:now, glance(options[:in])) if @probe

      time = bystander?(asker(name)) ? glance(options[:in]) : tick(options[:in])
      # A class of the app's own that is a Time (class Stamp < Time) is given one
      # of its own, as Ruby gives it: the same moment, in the same zone.
      receiver.equal?(::Time) ? time : receiver.at(time)
    end

    # Date.today. (It takes the day the calendar was reformed, as ever:
    # Date.today(Date::GREGORIAN).)
    def at_today(_name, receiver, arguments, options, _block)
      return Doors::PASS unless options.empty? && arguments.size <= 1

      day = @probe ? probed(:today, now.to_date) : today
      receiver.jd(day.jd, arguments.empty? ? ::Date::ITALY : arguments.first)
    end

    # DateTime.now.
    def at_datetime(_name, receiver, arguments, options, _block)
      return Doors::PASS unless options.empty? && arguments.size <= 1

      time = @probe ? probed(:datetime, now) : tick
      receiver.jd(time.to_date.jd, time.hour, time.min, time.sec + time.subsec, Rational(time.utc_offset, 86_400),
        arguments.empty? ? ::Date::ITALY : arguments.first)
    end

    # Time#initialize, where everything else ends that makes a Time without
    # saying which: Time.new, a class of the app's own (class Stamp < Time;
    # Stamp.new), on the way through an initialize of its own or not. Ruby fills
    # the object straight from the operating system's clock. Here it is filled
    # with this clock's time, the way Time.at would fill it: the moment, then the
    # zone. (What is said besides - a time, or something to refuse - is as ever.)
    def at_new(_name, time, arguments, options, _block)
      return Doors::PASS unless arguments.empty? && (options.keys - %i[in precision]).empty?

      moment = tick.getutc
      time.__send__(REAL_INITIALIZE, moment.year, moment.month, moment.day, moment.hour, moment.min, moment.sec + moment.subsec, in: "UTC")
      options[:in] ? time.localtime(options[:in]) : time.localtime
    end

    # Process.clock_gettime: the operating system's clock answers as ever. That it
    # was asked is noted.
    #
    # One who asks is answered by this clock instead: Ruby's own uuid_v7
    # (SecureRandom.uuid_v7), which puts the time of day at the front of the id it
    # makes - to the millisecond, or finer - so that ids sort by when they were
    # made (see stamp for what it is told).
    def at_clock_gettime(name, _receiver, arguments, _options, _block)
      if WALL.include?(arguments.first)
        frame = asker(name)
        if @probe.nil? && arguments.size <= 2 && (unit = UNITS[arguments.fetch(1, :float_second)]) && stamping_an_id?(frame)
          @ids ||= "#{frame.absolute_path || frame.path}:#{frame.lineno}"
          return unit.call(stamp)
        end

        asked_the_system(frame)
      elsif STEADY.include?(arguments.first) then timed(asker(name))
      end
      Doors::PASS
    end

    # The time an id is told that is made now (uuid_v7), in seconds.
    #
    # Where states are held against the states of the search - in the search
    # itself, and in every re-check that goes by what the search kept - it is the
    # second the world is in, and nothing below it. An id is data, and its digits
    # are kept as they are: milliseconds in it would be another id at every pace
    # the clock is made to keep, and nothing could tell that this is the same id
    # as before. Nor are the seconds part of it that a re-check lets pass between
    # steps, or begins later by (see wait, dawn=). The clock is not moved for it;
    # that an id was made is counted (see crest).
    #
    # So in the search every such id says "made at the very start of this
    # second": it is earlier than every time read in that second, and ids of one
    # second sort by their random parts - what happens in the app to ids made
    # within one millisecond, and to no others. That is one of the things the
    # app can meet, and not the usual one. The other is lived through where
    # nothing is held against the search (+moving+ - a run made from scratch to
    # see a finding again, a real execution; and one re-check that goes through
    # the whole world this way and knows the ids apart by their random parts,
    # see Explorer#audit_stamps): there an id is one more reading of this clock,
    # and carries what the clock shows then - the seconds waited among it. An id
    # made a millisecond after another sorts after it, and the time it carries is
    # later than a time read a millisecond before.
    def stamp
      unless @moving
        @marks += 1
        crest
        return Rational(@base - @waited - (@dawn && @origin ? @origin - @dawn : 0))
      end

      tick
      @base + Rational(@count, 1_000_000)
    end

    # Is the one who asks for the time of day at +frame+ Ruby's own uuid_v7?
    def stamping_an_id?(frame)
      path = frame&.absolute_path || frame&.path
      !path.nil? && frame.base_label == "uuid_v7" && path.start_with?(RUBYS_OWN) && path.end_with?("/random/formatter.rb")
    end

    # The times of files (File.mtime, File#mtime, File::Stat#mtime, ...): read as
    # ever, and noted.
    def at_file_time(label, _receiver, _arguments, _options, _block)
      read_a_file(asker(label[/\w+\z/]), label)
      Doors::PASS
    end

    # sleep. Resting is time, too (see rest), and is not waited for: the clock
    # moves instead. Two things are otherwise. Where the block is waiting for a
    # thread it started (see company?), the wait is a real one - it is the app's
    # way of letting that thread get on. And inside Timeout.timeout the rest is
    # measured against the limit (see at_timeout, bounded).
    def at_sleep(_name, receiver, arguments, _options, _block)
      limit = nearest if @limits.any? && @worldly && Thread.current == @home
      return Doors::PASS unless rests?(arguments) || (limit && arguments.empty?)

      frame = caller_locations(2, 1).first
      return bounded(limit, receiver, arguments.first, frame) if limit && !company?
      return rest(arguments.first, frame) unless company?

      began = SYSTEM.call(::Process::CLOCK_MONOTONIC)
      begin
        receiver.__send__(REAL_SLEEP, *arguments)
      rescue ::SignalException, ::SystemExit, Stuck
        raise
      rescue ::Exception # rubocop:disable Lint/RescueException
        rest((SYSTEM.call(::Process::CLOCK_MONOTONIC) - began).round(1), frame, cut: true)
        raise
      ensure
        really = SYSTEM.call(::Process::CLOCK_MONOTONIC) - began
        @limits.each { |open| open.waited += really }
      end
      @limits.each { |open| open.rested += arguments.first.to_r }
      rest(arguments.first, frame)
    end

    # Timeout.timeout(seconds) { ... }. In the app the limit is kept by a thread
    # of Timeout's own, on the operating system's clock: the block is cut once so
    # many real seconds have gone by. Here a rest takes no real time at all. Left
    # at that, a limit would never run out while the app sleeps (sleep 3 inside a
    # limit of two seconds would simply return), and on an app that polls (sleep 1
    # until ...) it would run out after hours of this clock's time.
    #
    # So a limit is kept on this clock, on which time passes by resting and by
    # nothing else - what the app computes in between takes no time, here as
    # everywhere on this clock. A rest that ends before the limit is up is the
    # clock moving, as ever. The rest during which the limit runs out is cut
    # there: the clock is moved to where the limit is up, and Timeout itself ends
    # the rest - its timer is running, so what is raised, and how, is its own
    # doing and no imitation. That wait is a real one. So that it is a short one,
    # the timer is set to no more than WAIT real seconds: on this clock it says
    # nothing about when the limit is up, it is only there to cut the rest.
    #
    # Two things nobody can say from this clock, and both are noted:
    #
    #   * A rest that ends in the very second in which the limit is up. In the app
    #     either may come first, from one run to the next. Which one does here is
    #     for whoever runs the world to say (see ties), and to try both.
    #   * Real time that mattered: work that took so long, really, that the limit
    #     was as good as up without any rest - or a wait that is no rest of this
    #     clock's (for another thread, for a socket) which the timer cut (see race).
    def at_timeout(_name, receiver, arguments, options, block)
      length = limited(arguments.first)
      return Doors::PASS unless length && block && @worldly && Thread.current == @home

      frame = caller_locations(2, 1).first
      began = SYSTEM.call(::Process::CLOCK_MONOTONIC)
      armed = [length, WAIT].min.to_f
      # A limit inside a limit. Its timer is to go off before the timers of the
      # ones around it, and well apart from them: two that go off together are both
      # raised, and the second lands wherever the block has got to by then. (Where
      # there is no room left for that, the ones around it are about to go off by
      # the time things really took - which is noted when it happens.)
      if @limits.any?
        others = @limits.map { |open| open.began + open.armed }
        room = (others.min - began) / 2
        armed = room >= APART ? [armed, room].min : others.max - began + APART
      end
      limit = Limit.new(length, began, @base + length, 0r, 0.0, false, false, armed)
      @limits.push(limit)
      begin
        # (The block is told the limit, as ever: the one the app set.)
        answer = receiver.__send__(REAL_TIMEOUT, armed, *arguments.drop(1), **options) { block.call(arguments.first) }
        close(frame, :work) if !limit.over && limit.rested + worked(limit) > limit.length - MARGIN
        answer
      rescue ::SignalException, ::SystemExit, Stuck
        raise
      rescue ::Exception # rubocop:disable Lint/RescueException
        # Cut by the timer where this clock did not see the limit run out.
        close(frame, :real) if !limit.cut && SYSTEM.call(::Process::CLOCK_MONOTONIC) - limit.began >= limit.armed
        raise
      ensure
        @limits.pop
      end
    end

    # system, spawn, `...`, Process.spawn, IO.popen, PTY.spawn: another program is
    # run as ever. That it was run is noted: the time it reads is not this clock's
    # (`date +%s`), and what it does nobody here sees.
    def at_program(name, _receiver, arguments, _options, _block)
      words =
        if name == "popen" then [arguments.find { |argument| argument.is_a?(String) || argument.is_a?(Array) }].compact
        else arguments.reject { |argument| argument.is_a?(Hash) }
        end
      ran_a_program(caller_locations(2, 12), name, words)
      Doors::PASS
    end

    # open, IO.read, IO.readlines, IO.foreach, IO.write: given "|command" in the
    # place of a file's name they run the command (until Ruby 4.0).
    def at_pipe(name, receiver, arguments, _options, _block)
      command = piped(name, receiver, arguments.first)
      ran_a_program(caller_locations(2, 12), name, [command]) if command
      Doors::PASS
    end

    # fork. What the other process does - run another program (exec), go on with
    # the app's code - it does on its own, at a time of its own.
    #
    # (The door stands at Process._fork, where every fork passes. On the way
    # there are the gems that hook into it as Ruby means them to - a module in
    # front of Process with a _fork of its own: Active Support, sqlite3. The one
    # who asked is the one who called fork.)
    def at_fork(name, _receiver, _arguments, _options, _block)
      ran_a_program(caller_locations(2, 16).reject { |frame| frame.base_label == "_fork" }, name, NONE, :fork)
      Doors::PASS
    end

    # (called at the door to the operating system's clock)
    def asked_the_system(frame)
      path = frame&.absolute_path || frame&.path
      return if @wall || path.nil? || path.match?(WATCHERS)
      if path.match?(REPORTER)
        @stamped ||= [path, frame.lineno]
        @reached = Clock.stamped_for(frame)
        return unless @reached
      end
      @wall = "#{path}:#{frame.lineno}"
    end

    # (called at the same door, for the clocks that only say how much time has
    # gone by) Only the app's own code is noted: gems time what they do all day.
    def timed(frame)
      path = frame&.absolute_path || frame&.path
      @steady ||= "#{path}:#{frame.lineno}" if ours?(path)
    end

    # (called at the doors to the times of files) Again only the app's own code:
    # Rails and the gems look at files' times to see whether they have changed.
    def read_a_file(frame, method)
      path = frame&.absolute_path || frame&.path
      @files ||= ["#{path}:#{frame.lineno}", method] if ours?(path)
    end

    # (called at the doors through which another program is run) Only the app's
    # own code is noted, as with the clocks above: +frames+ are the callers, the
    # nearest first, and the one that counts is the first that is not handing the
    # call on - Ruby's own library (Open3), a method a gem has put on the door
    # +name+. +words+ is what was to be run.
    def ran_a_program(frames, name, words, kind = :program)
      frame = frames.find { |candidate| !handed_on?(candidate, name) }
      path = frame&.absolute_path || frame&.path
      return unless ours?(path)

      @program ||= ["#{path}:#{frame.lineno}", words.flatten.grep(String).join(" ").gsub(/\s+/, " ").strip[0, 80], kind]
    end

    # The operating system's clock, by a door that nobody has had the chance to
    # put anything on: taken when this file was read, before the app was (and
    # before the doors were put up).
    SYSTEM = Process.method(:clock_gettime)

    # The names under which Ruby's own methods are kept behind two of the doors.
    REAL_INITIALIZE = Doors.real(:initialize)
    REAL_SLEEP = Doors.real(:sleep)
    REAL_TIMEOUT = Doors.real(:timeout)
    private_constant :REAL_INITIALIZE, :REAL_SLEEP, :REAL_TIMEOUT

    # A limit that is open (see at_timeout). +length+: its seconds. +began+: when
    # it was set, by the operating system's clock. +due+: where this clock stands
    # when it is up. +rested+: the seconds of rest since it was set, on this
    # clock. +waited+: the real seconds spent waiting since then (the rest of the
    # real time is work). +cut+: this clock has seen it run out. +over+: a rest
    # that ended as it was up has been let end (see ties). +armed+: the real
    # seconds Timeout's timer was set to.
    Limit = Struct.new(:length, :began, :due, :rested, :waited, :cut, :over, :armed)
    # Real seconds. Work that comes this close to a limit, by the time it really
    # took, may or may not be done in time on another day.
    MARGIN = 0.25
    # The most real seconds Timeout's timer is set to. (Work inside a limit that
    # really takes longer is cut by it, and is noted as such: see race.)
    WAIT = 1
    # Real seconds that lie at least between two timers that are set at once.
    APART = 0.05
    # Real seconds to wait beyond a limit for Timeout's timer to end a rest.
    GRACE = 5
    private_constant :Limit, :MARGIN, :GRACE, :WAIT, :APART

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
      # Where Ruby keeps its own library.
      RUBYS_OWN = "#{RbConfig::CONFIG["rubylibdir"]}/"
      # What Process.clock_gettime makes of a time (a Rational of seconds since
      # 1970), by the unit it is asked for.
      UNITS = {
        float_second: ->(seconds) { seconds.to_f },
        float_millisecond: ->(seconds) { (seconds * 1_000).to_f },
        float_microsecond: ->(seconds) { (seconds * 1_000_000).to_f },
        second: ->(seconds) { seconds.floor },
        millisecond: ->(seconds) { (seconds * 1_000).floor },
        microsecond: ->(seconds) { (seconds * 1_000_000).floor },
        nanosecond: ->(seconds) { (seconds * 1_000_000_000).floor }
      }.freeze
      # Whom a stamp reached, where that cannot be said.
      UNKNOWN = [:unknown, nil, nil].freeze
      # Where Rails' event reporter stamps an event (see Clock.stamped_for).
      REPORTER = %r{/active_support/event_reporter\.rb\z}
      # The clocks of the operating system that say how much time has gone by.
      STEADY = %i[
        CLOCK_MONOTONIC CLOCK_MONOTONIC_RAW CLOCK_MONOTONIC_COARSE CLOCK_MONOTONIC_FAST CLOCK_MONOTONIC_PRECISE
        CLOCK_BOOTTIME CLOCK_UPTIME CLOCK_UPTIME_RAW CLOCK_UPTIME_FAST CLOCK_UPTIME_PRECISE
      ].filter_map { |name| Process.const_get(name) if Process.const_defined?(name) }.push(
        :TIMES_BASED_CLOCK_MONOTONIC, :MACH_ABSOLUTE_TIME_BASED_CLOCK_MONOTONIC
      ).freeze
      # The methods that tell the time of a file.
      FILE_TIMES = %i[mtime atime ctime birthtime].freeze
      # The methods of IO that run a command when they are given "|command" in the
      # place of a file's name (as Kernel#open does) - in a Ruby that still does.
      PIPED = %i[read binread readlines foreach write binwrite].freeze
      PIPES = RUBY_VERSION.to_i < 4
      # Through how many hands a call may be passed on to a door (see asker).
      HANDS = 6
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

      # Do the doors, asked from the top, still give this clock's time (to the
      # second)? The clock does not move: at the bottom it only says where it
      # stands, and that it was reached at all.
      def on_time?
        @probe = []
        moment = ::Time.now
        day = ::Date.today
        both = ::DateTime.now
        reached = @probe
        @probe = nil
        here = now
        %i[now today datetime].all? { |door| reached.include?(door) } &&
          (moment.to_r - here.to_r).abs < 1 && day == here.to_date && (both.to_time.to_r - here.to_r).abs < 1
      rescue StandardError
        false
      ensure
        @probe = nil
      end

      def probed(door, answer)
        @probe << door
        answer
      end

      # The methods that answer at the three doors right now, whoever put them there.
      def facing
        STUBBED.to_h { |owner, name| [[owner, name], owner.method(name)] }
      end

      # Begins to keep the world's time: from here on the doors ask this clock.
      def install
        Clock.stand
        @installed = true
        @home = Thread.current
        @root = defined?(Rails.root) && Rails.root ? "#{Rails.root}/" : nil
        @faces = facing
        # A class of the app that is being loaded: its body, and what the body calls.
        @bodies = 0
        @watching = TracePoint.new(:class, :end) do |trace|
          next unless ours?(trace.path.to_s)

          if trace.event == :class then @bodies += 1
          elsif @bodies.positive? then @bodies -= 1
          end
        end
        @watching.enable
        Clock.watch_reporters if defined?(::ActiveSupport::EventReporter)
        Clock.keeping = self
      end

      # The frame of whoever asked at the door +name+ (for the at_ methods, which
      # the door calls): the nearest caller that is not handing the call on.
      def asker(name)
        frame = caller_locations(3, 1)&.first
        return frame unless frame && handed_on?(frame, name)

        caller_locations(3, HANDS)&.find { |candidate| !handed_on?(candidate, name) }
      end

      # Is the method at +frame+ only passing a call to the door +name+ along:
      # Ruby's own library for running programs, or a method that a gem has put on
      # the door (Timecop's now_with_mock_time, a tracer's spawn)? A method of the
      # app's own never is - what the app asks, the app asks.
      def handed_on?(frame, name)
        path = (frame.absolute_path || frame.path).to_s
        path.match?(HANDED_ON) || (!ours?(path) && Doors.handing_on?(frame, name))
      end

      # The limit Timeout.timeout was given, in seconds; nil where it sets none
      # (nil, zero).
      def limited(seconds)
        return nil if seconds.nil? || (seconds.respond_to?(:zero?) && seconds.zero?)

        seconds.respond_to?(:to_r) ? seconds.to_r : Rational(seconds.to_f)
      rescue StandardError
        nil
      end

      # The limit that is up first, of those that are open, on this clock.
      def nearest
        @limits.min_by { |limit| limit.length - limit.rested }
      end

      # The real seconds of work (and not of waiting) since +limit+ was set.
      def worked(limit)
        SYSTEM.call(::Process::CLOCK_MONOTONIC) - limit.began - limit.waited
      end

      # A rest of +seconds+ (nil: for ever) while +limit+ is the nearest one.
      def bounded(limit, receiver, seconds, frame)
        amount = seconds&.to_r
        after = amount && limit.rested + amount
        if !limit.over && after && (after < limit.length || (after == limit.length && tie(frame) == :sleeper))
          if after == limit.length then limit.over = true
          elsif after + worked(limit) > limit.length - MARGIN then close(frame, :work)
          end
          @limits.each { |open| open.rested += amount }
          return rest(seconds, frame)
        end
        unless limit.over || after == limit.length
          if limit.rested + worked(limit) > limit.length - MARGIN then close(frame, :work)
          elsif @limits.any? { |open| !open.equal?(limit) && open.began + open.armed < limit.began + limit.armed } then close(frame, :nested)
          end
        end
        run_out(limit, receiver, seconds, frame)
      end

      # A rest ends in the very second in which a limit is up. Says who is first.
      def tie(frame)
        @tied ||= "#{frame&.absolute_path || frame&.path}:#{frame&.lineno}"
        @ties
      end

      # Real time got in the way of a limit (see at_timeout).
      def close(frame, kind)
        @race ||= ["#{frame&.absolute_path || frame&.path}:#{frame&.lineno}", kind]
      end

      # +limit+ is up during this rest. The clock is moved to where it is up, and
      # then Timeout's own timer is waited for.
      def run_out(limit, receiver, seconds, frame)
        limit.cut = true
        passed = limit.length - limit.rested
        @limits.each { |open| open.rested += passed } if passed.positive?
        ahead = limit.due - @base
        rest(ahead.denominator == 1 ? ahead.to_i : ahead.to_f.round(3), frame, cut: true) if ahead.positive?
        began = SYSTEM.call(::Process::CLOCK_MONOTONIC)
        begin
          receiver.__send__(REAL_SLEEP, [limit.began + limit.armed.to_f - began, 0].max + GRACE)
        ensure
          really = SYSTEM.call(::Process::CLOCK_MONOTONIC) - began
          @limits.each { |open| open.waited += really }
        end
        # (Not reached while the limit is kept by Timeout's timer. Somebody else
        # keeps it - a scheduler of fibers - and nobody here knows when it is up.)
        close(frame, :lost)
        seconds ? seconds.to_r.round : 0
      end

      # The command that open(name) or IO.read(name) would run in the place of
      # reading a file, if it would: what follows the "|" a name begins with.
      def piped(door, receiver, name)
        return nil unless PIPES

        text =
          if door == "open" then name.respond_to?(:to_open) ? nil : String.try_convert(name)
          elsif !receiver.equal?(::IO) then nil
          elsif name.is_a?(String) then name
          elsif name.respond_to?(:to_path) then name.to_path
          else String.try_convert(name)
          end
        text.is_a?(String) && text.start_with?("|") ? text[1..].to_s : nil
      rescue StandardError
        nil
      end

  end
end
