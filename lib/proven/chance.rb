# frozen_string_literal: true

require "securerandom"
require "proven/doors"
require "proven/tokens"

module Proven
  # Notices when a number is drawn at random.
  #
  # A step that draws a number can end in as many ways as there are numbers to
  # draw, and running it again only shows another one of them: the one in a
  # hundred may never come up. So a draw is not left to be found by running the
  # step twice. Ruby's own doors to chance are watched - rand, Random.rand,
  # sample, shuffle, a generator made without a seed, a generator that was not
  # made from a seed in the very block that draws from it, a generator whose seed
  # is the time it is, the seed Ruby drew for itself, SecureRandom's numbers - and
  # a world in which one of them was used is not called proved.
  #
  # Nothing is changed: the number drawn is the one that would have been drawn.
  # Only the fact is passed on, with the place it happened, to whoever listens.
  #
  # A door is a method put where Ruby's own is (see Doors): it says that it was
  # passed and calls the one that was there. The doors are put up once, before
  # the app boots, and stay; what a gem later chains onto rand, it chains onto
  # the door. In a Ractor of the app's a door only calls Ruby's method: what is
  # drawn there is not heard (a block that starts a Ractor is not judged at all,
  # see Runtime).
  #
  # Only a draw made by the app's own code is passed on - a file of the app (the
  # proof files are among them), not a gem. Gems draw all the time for ends of
  # their own that no behaviour hangs on: the id of a mail, the boundary of a
  # multipart body, the wait before a retry (Rails' own is reported as what it
  # is). A gem that decides something by a draw is found only the way everything
  # else kept outside the database is: by running each step more than once.
  # (Tokens - SecureRandom.hex, uuid, base58 - are not numbers to branch on, and
  # are not reported either; one that is written down shows as a difference
  # between two runs.)
  #
  # A gem that only hands a draw on is no drawer of its own, and it is whoever
  # called it that drew:
  #
  #   * A method of a gem that has the very name of the draw it makes:
  #     `Server.all.sample` reaches Array#sample through Active Record's `sample`.
  #     So has a method a gem chained onto the draw under the names that are the
  #     custom for it (rand_with_logging, rand_without_logging).
  #   * A method that passes on a call it does not know: `list.try(:sample)`,
  #     `list.then(&:sample)`, a delegator (delegate_missing_to, SimpleDelegator,
  #     Forwardable), `index_with(&:sample)`. What tells it from a drawer is its
  #     own line: a gem that draws for an end of its own says so there (rand,
  #     sample, SecureRandom ...), and one that passes a call on names nothing of
  #     the kind (public_send(*args), yield, __send__(name)). Ruby's own methods
  #     that are written in Ruby (then, tap, times) say nothing of their own
  #     either.
  module Chance
    # What a generator that was given the time for a seed is called (see generator).
    TIMED = "Random.new(시각)"

    class << self
      # Called with what was drawn and where: ("rand", "app/models/order.rb:12").
      attr_accessor :listener

      # +root+: the app's root, where Rails cannot be asked yet (before the app is
      # booted).
      def install(root = nil)
        root ||= Rails.root
        @root = "#{root}/"
        @vendored = "#{root}/vendor/"
        return if @installed

        # (What each block says is what drawn takes: what was drawn, the name of the
        # method under which a gem may have handed the draw on, and the generator
        # that was asked, if it was one.)
        stand(::Kernel, :rand) { %w[rand rand] }
        stand(::Kernel.singleton_class, :rand) { %w[rand rand] }
        stand(::Random.singleton_class, :rand) { %w[Random.rand rand] }
        stand(::Random.singleton_class, :random_number) { %w[Random.random_number random_number] }
        # Bytes asked of Ruby's generator are numbers by another name.
        stand(::Random.singleton_class, :bytes) { %w[Random.bytes bytes] }
        stand(::Random.singleton_class, :urandom, kept: true) { %w[Random.urandom urandom] }
        # A seed drawn at random, and the one Ruby drew for itself when it started.
        stand(::Random.singleton_class, :new_seed) { %w[Random.new_seed new_seed] }
        stand(::Random.singleton_class, :seed) { %w[Random.seed seed] }
        # Seeding Ruby's own generator. What srand answers is the seed that was
        # there - one Ruby drew. And what it sets does not hold here: every process
        # of Proven's is forked, and Ruby seeds its generator anew after a fork
        # (see CLI#boot_draw_note).
        stand(::Kernel, :srand) { %w[srand srand] }
        stand(::Kernel.singleton_class, :srand) { %w[srand srand] }
        stand(::Random.singleton_class, :srand) { %w[Random.srand srand] }
        # The numbers a generator gives: a draw, unless the generator was made from
        # a seed in this very block (see seeded?). So is the seed it tells.
        stand(::Random::Base, :rand) { |generator| ["Random#rand", "rand", generator] unless seeded?(generator) }
        stand(::Random::Base, :random_number) { |generator| ["Random#random_number", "random_number", generator] unless seeded?(generator) }
        stand(::Random::Base, :seed) { |generator| ["Random#seed", "seed", generator] unless seeded?(generator) }
        # (Whatever else a generator is asked for - hex, uuid, base64 - it makes
        # from its bytes.)
        stand(::Random::Base, :bytes) { |generator| ["Random#bytes", "bytes", generator] unless seeded?(generator) }
        # Drawing from a list with a generator of one's own (random:) is a draw like
        # any other - SecureRandom and Random are as random as the default - unless
        # the generator was made from a seed in this very block.
        stand(::Array, :sample) { |_list, _arguments, options| ["sample", "sample", options[:random]] unless seeded?(options[:random]) }
        stand(::Array, :shuffle) { |_list, _arguments, options| ["shuffle", "shuffle", options[:random]] unless seeded?(options[:random]) }
        stand(::Array, :shuffle!) { |_list, _arguments, options| ["shuffle!", "shuffle!", options[:random]] unless seeded?(options[:random]) }
        stand(::SecureRandom.singleton_class, :random_number) { %w[SecureRandom.random_number random_number] }
        stand(::SecureRandom.singleton_class, :rand) { %w[SecureRandom.rand rand] }
        # The bytes OpenSSL hands out - the salt of a password digest, the IV of an
        # encrypted value - are nothing an app branches on, and are not reported.
        # The door is there for a proof that has them kept (see Tokens). (Rails
        # loads OpenSSL while it boots; here it is loaded a moment earlier, so that
        # the door stands before anything of the app is read.)
        require "openssl"
        Doors.stand(::OpenSSL::Random.singleton_class, :random_bytes, kept(:random_bytes))
        # The letters a library chooses one by one for a token (alphanumeric, and
        # Rails' base58 and base36 by way of it) are drawn as numbers, a few
        # letters each. For a proof that has its bytes kept they are one asking
        # (see Tokens.choosing).
        if ::Random::Formatter.private_instance_methods(false).include?(:choose) || ::Random::Formatter.instance_methods(false).include?(:choose)
          Doors.stand(::Random::Formatter, :choose,
            "return ::Proven::Tokens.choosing(*arguments.first(2)) { #{Doors.real(:choose)}(*arguments, **options, &block) } if ::Proven::Tokens.on?")
        end
        watch_generators_made
        @installed = true
      end

      # Was +generator+ made from a seed in the block that is running now (a step,
      # a setup, a check)? Then it gives the same numbers every time that block is
      # run. No other generator does: one made without a seed is seeded anew by
      # every process, and one that was made earlier - while the app booted, while
      # a class was read, in a step before this one - gives the number whose turn
      # it is, and how many it has given so far is in no state Proven follows.
      def seeded?(generator)
        @seeded ? @seeded.key?(generator) : false
      end

      def seeded(generator)
        (@seeded ||= ObjectSpace::WeakMap.new)[generator] = true
      end

      # Notes which process made +generator+ (see inherited).
      def made(generator)
        (@made ||= ObjectSpace::WeakMap.new)[generator] = ::Process.pid
      end

      # (called where a block begins) The generators made so far are not this
      # block's.
      def forget
        @seeded = nil
        @seeds = nil
      end

      # The seeds the app's own code has given to generators in the block that is
      # running, with where: [["42", "/app/models/roll.rb:3"], ...]. They are part
      # of what the block did. A seed that is another one when the same block is
      # run again from the same state came from something no state holds (the
      # digits of the clock, an address in memory), and the numbers of such a
      # generator are as good as drawn.
      def seeds
        (@seeds || []).dup.freeze
      end

      # The first generator this process heard the app make with the time it is
      # for a seed: [what, where], or nil. Every run that begins in the same
      # second gives such a generator the same seed: runs that are made to see
      # whether something shows every time must not all begin in one second (see
      # Explorer#keeps_showing).
      def timed
        @timed&.first == ::Process.pid ? @timed.drop(1) : nil
      end

      # The first draw this process heard the app make from a generator that was
      # handed down to it - one made before the process was forked: while the app
      # booted, while a class or a proof file was read. ["Random#rand", "/app/models/roll.rb:3"],
      # or nil.
      #
      # Every process of Proven's is forked from the one that booted the app, and
      # gets such a generator in the very place it was left in: they all draw the
      # same numbers from it. (The numbers of Ruby's own generator - rand - differ
      # from process to process: Ruby seeds it anew after a fork. So do those of a
      # generator the process made itself without a seed.) A run that comes out the
      # same in a second process is therefore no sign that it would come out the
      # same in the real app, where every process has numbers of its own: it was
      # run with the very same luck. See Explorer#from_scratch.
      def inherited
        @inherited&.first == ::Process.pid ? @inherited.drop(1) : nil
      end

      # Listens, for as long as the block runs, to the numbers the app's own code
      # draws, and returns them with where: [["rand", "config/initializers/x.rb:3"], ...].
      # (For the times before any world: while the app boots, while a proof file is
      # read. A generator that is only made then has drawn nothing yet; what it gives
      # later is heard when it is asked.)
      def overhear
        draws = []
        before = listener
        self.listener = ->(what, place) { draws << [what, place.delete_prefix(@root)] unless what.start_with?("Random.new") || draws.size >= 8 }
        yield
        draws
      ensure
        self.listener = before
      end

      # (called by a door, see stand) Asks the door's block whether this call is a
      # draw, and passes one on.
      def passed(door, receiver, arguments, options)
        said = @doors[door].call(receiver, arguments, options)
        drawn(*said) if said
      end

      # (called by the door where a generator is made) A generator made without a
      # seed draws its seed at random. One that is given a seed is remembered as
      # that for as long as the block runs. (Looked at where the seed arrives, and
      # not at Random.new: a class of the app's own that is a Random may take
      # anything in its new.)
      #
      # A seed that is the time it is (Random.new(Time.now.to_i), the old way of
      # asking for numbers that differ) is no seed in that sense: it is another one
      # every second. Such a generator is a draw where it is made.
      def generator(made, arguments, options)
        self.made(made)
        if arguments.empty? && options.empty? then drawn("Random.new")
        elsif Clock.reading?(arguments.first)
          where = drawn(TIMED)
          @timed = [::Process.pid, TIMED, where] if where && !timed
        else
          seeded(made)
          sown(arguments.first)
        end
      end

      # (called by passed and generator, which a door calls)
      # +name+: the method that drew, where a gem's method of that name may have
      # handed the draw on. +generator+: what was asked for the number, where that
      # is not Ruby's own generator.
      def drawn(what, name = nil, generator = nil)
        kept = generator.is_a?(::Random::Base) && !made_here?(generator) && !inherited
        return unless listener || kept

        frames = caller_locations(3, name ? HANDS : 1)
        # (A generator's own library - hex, alphanumeric - is on the way to the
        # generator, not the one who asked. Of SecureRandom it is what makes
        # tokens, which are not reported.)
        frame = name ? frames.find { |candidate| !passing?(candidate, name, generator.is_a?(::Random::Base)) } : frames.first
        path = place(frame)
        return unless path && ours?(path)

        where = "#{path}:#{frame.lineno}"
        @inherited = [::Process.pid, what, where] if kept
        listener&.call(what, where)
        where
      end

      private
        # Through how many hands a draw may be passed on.
        HANDS = 16
        # How many seeds of one block are kept.
        SEEDS = 16

        # (called by generator, which a door calls) Notes a seed the app's own
        # code gave (see seeds).
        def sown(seed)
          return unless listener && (@seeds.nil? || @seeds.size < SEEDS)

          frame = caller_locations(3, 1).first
          path = place(frame)
          return unless path && ours?(path)

          (@seeds ||= []) << [seed.is_a?(::Numeric) ? seed.to_i.to_s : seed.class.name, "#{path}:#{frame.lineno}"]
        rescue ::FloatDomainError
          nil
        end

        # The words by which code asks for something random.
        DRAWS = /\b(?:rand|random_number|sample|shuffle!?|bytes|random_bytes|gen_random|urandom|hex|uuid(?:_v\d)?|base64|urlsafe_base64|
                    alphanumeric|base58|base36|new_seed|seed|srand|Random|SecureRandom)\b/x
        # Ruby's own library around a generator.
        LIBRARY = %r{/random/formatter\.rb\z|/securerandom\.rb\z}
        # This gem's own files (the doors).
        OWN = "#{File.dirname(__FILE__)}/"

        # Is the method at +frame+ only passing the draw +name+ along - so that it
        # is whoever called it that drew? (See the top of this file.) A method of
        # the app's own never is. +library+: the draw is a generator's, and the
        # library around generators only passes it along.
        def passing?(frame, name, library)
          path = place(frame) or return true
          return false if ours?(path)
          return true if path.start_with?("<internal:", OWN) || Doors.handing_on?(frame, name)
          return library if LIBRARY.match?(path)

          line = lines(path)[frame.lineno - 1]
          line.nil? || !DRAWS.match?(line)
        end

        # The lines of the file at +path+ (none where there is no such file: code
        # that was built from a string).
        def lines(path)
          (@lines ||= {})[path] ||= File.file?(path) ? File.readlines(path, chomp: true) : []
        rescue StandardError
          @lines[path] = []
        end

        # Puts a door where +owner+ answers +name+ (see Doors.stand). The block is
        # given the receiver and what the method was called with, and says what was
        # drawn - what drawn takes - or nil if this call is no draw. Then the method
        # that was there answers.
        #
        # +kept+: the door hands out random bytes that a proof may have kept (see
        # Tokens): while a block of such a proof runs, Tokens says what the answer is.
        def stand(owner, name, kept: false, &door)
          (@doors ||= []) << door
          heard = "::Proven::Chance.passed(#{@doors.size - 1}, self, arguments, options)"
          heard = "#{heard}\n#{kept(name)}" if kept
          Doors.stand(owner, name, heard)
        end

        # What a door that hands out random bytes does on the way (Ruby source, see
        # Doors.stand) where the bytes are being kept.
        def kept(name)
          "return ::Proven::Tokens.draw(arguments.first) { #{Doors.real(name)}(*arguments) } if ::Proven::Tokens.on?"
        end

        def watch_generators_made
          Doors.stand(::Random::Base, :initialize, "::Proven::Chance.generator(self, arguments, options)")
        end

        # Was +generator+ made by this very process? (One that is not on record was
        # made before the doors were put up, or is a copy of another: not here.)
        def made_here?(generator)
          @made ? @made[generator] == ::Process.pid : false
        end

        def ours?(path)
          (path.start_with?(@root) && !path.start_with?(@vendored)) || Proven.proof_file?(path)
        end

        # The file a frame belongs to. (Code that was built from a string - eval,
        # class_eval - belongs to the file that built it. A file of the app that is
        # a link to one elsewhere belongs to the app: it is known by the path it
        # was loaded by.)
        def place(frame)
          return nil unless frame

          paths = [frame.absolute_path, frame.path].compact.map { |path| path[/\A\(eval at (.+):\d+\)\z/, 1] || path }
          paths.find { |path| ours?(path) } || paths.first
        end
    end
  end
end
