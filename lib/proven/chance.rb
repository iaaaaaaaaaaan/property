# frozen_string_literal: true

require "securerandom"

module Proven
  # Notices when a number is drawn at random.
  #
  # A step that draws a number can end in as many ways as there are numbers to
  # draw, and running it again only shows another one of them: the one in a
  # hundred may never come up. So a draw is not left to be found by running the
  # step twice. Ruby's own doors to chance are watched - rand, Random.rand,
  # sample, shuffle, a generator made without a seed, a generator that was not
  # made from a seed in the very block that draws from it, the seed Ruby drew for
  # itself, SecureRandom's numbers - and a world in which one of them was used is
  # not called proved.
  #
  # Nothing is changed: the number drawn is the one that would have been drawn.
  # Only the fact is passed on, with the place it happened, to whoever listens.
  #
  # A door is a method put where Ruby's own is: it says that it was passed and
  # calls the one that was there. It is not a module put in front of the class
  # (prepend). A gem that later chains a method of its own onto rand the old way
  # - alias_method :rand_without_log, :rand, then a new rand that calls it - would
  # alias such a module's method, and the two would call each other for ever. A
  # method that stands where the old one stood can be aliased, wrapped and held
  # like any other. The doors are put up once, before the app boots, and stay.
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
  # A gem that only hands a draw on is no drawer of its own: `Server.all.sample`
  # reaches Array#sample through Active Record's `sample`, which does nothing but
  # pass it along. A method of a gem that has the very name of the draw it makes
  # is taken for that, and it is whoever called it that drew. So is a method a
  # gem chained onto the draw under the names that are the custom for it
  # (rand_with_logging, rand_without_logging).
  module Chance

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
        quietly do
          stand(::Kernel, :rand) { %w[rand rand] }
          stand(::Kernel.singleton_class, :rand) { %w[rand rand] }
          stand(::Random.singleton_class, :rand) { %w[Random.rand rand] }
          stand(::Random.singleton_class, :random_number) { %w[Random.random_number random_number] }
          # A seed drawn at random, and the one Ruby drew for itself when it started.
          stand(::Random.singleton_class, :new_seed) { %w[Random.new_seed new_seed] }
          stand(::Random.singleton_class, :seed) { %w[Random.seed seed] }
          # The numbers a generator gives: a draw, unless the generator was made from
          # a seed in this very block (see seeded?). So is the seed it tells.
          stand(::Random::Base, :rand) { |generator| ["Random#rand", "rand", generator] unless seeded?(generator) }
          stand(::Random::Base, :random_number) { |generator| ["Random#random_number", "random_number", generator] unless seeded?(generator) }
          stand(::Random::Base, :seed) { |generator| ["Random#seed", "seed", generator] unless seeded?(generator) }
          # Drawing from a list with a generator of one's own (random:) is a draw like
          # any other - SecureRandom and Random are as random as the default - unless
          # the generator was made from a seed in this very block.
          stand(::Array, :sample) { |_list, _arguments, options| ["sample", "sample", options[:random]] unless seeded?(options[:random]) }
          stand(::Array, :shuffle) { |_list, _arguments, options| ["shuffle", "shuffle", options[:random]] unless seeded?(options[:random]) }
          stand(::Array, :shuffle!) { |_list, _arguments, options| ["shuffle!", "shuffle!", options[:random]] unless seeded?(options[:random]) }
          stand(::SecureRandom.singleton_class, :random_number) { %w[SecureRandom.random_number random_number] }
          stand(::SecureRandom.singleton_class, :rand) { %w[SecureRandom.rand rand] }
          watch_generators_made
        end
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
        self.listener = ->(what, place) { draws << [what, place.delete_prefix(@root)] unless what == "Random.new" || draws.size >= 8 }
        yield
        draws
      ensure
        self.listener = before
      end

      # +name+: the method that drew, where a gem's method of that name may have
      # handed the draw on. +generator+: what was asked for the number, where that
      # is not Ruby's own generator.
      def drawn(what, name = nil, generator = nil)
        return unless listener

        frames = caller_locations(2, name ? HANDS : 1)
        frame = frames.shift
        path = place(frame)
        while name && path && !ours?(path) && handing_on?(frame, name) && frames.any?
          frame = frames.shift
          path = place(frame)
        end
        return unless path && ours?(path)

        where = "#{path}:#{frame.lineno}"
        @inherited = [::Process.pid, what, where] if generator.is_a?(::Random::Base) && !made_here?(generator) && !inherited
        listener.call(what, where)
      end

      private
        # Through how many hands a draw may be passed on.
        HANDS = 6

        # Is the method at +frame+ one that passes the draw +name+ along: one of that
        # very name, or one chained onto it (rand_with_logging, rand_without_logging)?
        def handing_on?(frame, name)
          label = frame.base_label.to_s
          label == name || (label.start_with?(name) && label.match?(/\A#{Regexp.escape(name.delete_suffix("!"))}_with(?:out)?_\w+[!?]?\z/))
        end

        # Puts a door where +owner+ answers +name+. The block is given the receiver
        # and what the method was called with, and says what was drawn - what drawn
        # takes - or nil if this call is no draw. Then the method that was there
        # answers: the owner's own, or the one the owner has from elsewhere (super).
        # Who may call it stays as it was.
        def stand(owner, name, &door)
          original = own(owner, name)
          hidden = owner.private_method_defined?(name)
          if original&.arity&.zero?
            owner.define_method(name) do
              said = door.call(self, [], {})
              Chance.drawn(*said) if said
              original.bind_call(self)
            end
          else
            owner.define_method(name) do |*arguments, **options, &block|
              said = door.call(self, arguments, options)
              Chance.drawn(*said) if said
              original ? original.bind_call(self, *arguments, **options, &block) : super(*arguments, **options, &block)
            end
          end
          owner.send(:private, name) if hidden
        end

        # A generator made without a seed draws its seed at random. One that is
        # given a seed is remembered as that for as long as the block runs. (Looked
        # at where the seed arrives, and not at Random.new: a class of the app's own
        # that is a Random may take anything in its new.)
        def watch_generators_made
          original = own(::Random::Base, :initialize)
          ::Random::Base.define_method(:initialize) do |*arguments, **options, &block|
            original ? original.bind_call(self, *arguments, **options, &block) : super(*arguments, **options, &block)
            Chance.made(self)
            if arguments.empty? && options.empty? then Chance.drawn("Random.new")
            else Chance.seeded(self)
            end
          end
          ::Random::Base.send(:private, :initialize)
        end

        # Was +generator+ made by this very process? (One that is not on record was
        # made before the doors were put up, or is a copy of another: not here.)
        def made_here?(generator)
          @made ? @made[generator] == ::Process.pid : false
        end

        # The method +owner+ itself has under that name (whoever stands in front of
        # it); nil if it has the method from elsewhere.
        def own(owner, name)
          method = owner.instance_method(name)
          method = method.super_method until method.nil? || method.owner == owner
          method
        end

        # Ruby warns, where it is asked to warn, that a method put in the place of
        # another discards the old one. These keep it.
        def quietly
          verbose = $VERBOSE
          $VERBOSE = nil
          yield
        ensure
          $VERBOSE = verbose
        end

        def ours?(path)
          (path.start_with?(@root) && !path.start_with?(@vendored)) || Proven.proof_file?(path)
        end

        # The file a frame belongs to. (Code that was built from a string - eval,
        # class_eval - belongs to the file that built it.)
        def place(frame)
          path = frame&.absolute_path || frame&.path
          path && (path[/\A\(eval at (.+):\d+\)\z/, 1] || path)
        end
    end
  end
end
