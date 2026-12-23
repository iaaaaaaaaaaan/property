# frozen_string_literal: true

require "securerandom"

module Proven
  # Notices when a number is drawn at random.
  #
  # A step that draws a number can end in as many ways as there are numbers to
  # draw, and running it again only shows another one of them: the one in a
  # hundred may never come up. So a draw is not left to be found by running the
  # step twice. Ruby's own doors to chance are watched - rand, Random.rand,
  # sample, shuffle, a generator made without a seed, the seed Ruby drew for
  # itself, SecureRandom's numbers - and a world in which one of them was used is
  # not called proved.
  #
  # Nothing is changed: the number drawn is the one that would have been drawn.
  # Only the fact is passed on, with the place it happened, to whoever listens.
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
  # is taken for that, and it is whoever called it that drew.
  module Chance

    class << self
      # Called with what was drawn and where: ("rand", "app/models/order.rb:12").
      attr_accessor :listener

      def install
        return if @installed

        @root = "#{Rails.root}/"
        @vendored = "#{Rails.root}/vendor/"
        ::Kernel.prepend(Private)
        ::Kernel.singleton_class.prepend(Draws)
        ::Random.singleton_class.prepend(Generator)
        ::Array.prepend(Lists)
        ::SecureRandom.singleton_class.prepend(Numbers)
        @installed = true
      end

      # +name+: the method that drew, where a gem's method of that name may have
      # handed the draw on.
      def drawn(what, name = nil)
        return unless listener

        frames = caller_locations(2, name ? HANDS : 1)
        frame = frames.shift
        path = place(frame)
        while name && path && !ours?(path) && frame.base_label == name && frames.any?
          frame = frames.shift
          path = place(frame)
        end
        return unless path && ours?(path)

        listener.call(what, "#{path}:#{frame.lineno}")
      end

      private
        # Through how many hands a draw may be passed on.
        HANDS = 6

        def ours?(path)
          path.start_with?(@root) && !path.start_with?(@vendored)
        end

        # The file a frame belongs to. (Code that was built from a string - eval,
        # class_eval - belongs to the file that built it.)
        def place(frame)
          path = frame&.absolute_path || frame&.path
          path && (path[/\A\(eval at (.+):\d+\)\z/, 1] || path)
        end
    end

    module Private
      private

      def rand(*)
        Chance.drawn("rand")
        super
      end
    end

    module Draws
      def rand(*)
        Chance.drawn("rand")
        super
      end
    end

    module Generator
      def rand(*)
        Chance.drawn("Random.rand")
        super
      end

      def random_number(*)
        Chance.drawn("Random.random_number")
        super
      end

      # A generator made without a seed draws its seed at random.
      def new(*arguments)
        Chance.drawn("Random.new") if arguments.empty?
        super
      end

      # A seed drawn at random, and the one Ruby drew for itself when it started.
      def new_seed
        Chance.drawn("Random.new_seed")
        super
      end

      def seed
        Chance.drawn("Random.seed")
        super
      end
    end

    # Drawing from a list with a generator of one's own (random:) is a draw like
    # any other - SecureRandom and Random are as random as the default - unless
    # the generator is one that was made from a seed: that one gives the same
    # numbers every time. (One made without a seed was reported when it was made.)
    module Lists
      def sample(*, **options)
        Chance.drawn("sample", "sample") unless options[:random].is_a?(::Random)
        super
      end

      def shuffle(**options)
        Chance.drawn("shuffle", "shuffle") unless options[:random].is_a?(::Random)
        super
      end

      def shuffle!(**options)
        Chance.drawn("shuffle!", "shuffle!") unless options[:random].is_a?(::Random)
        super
      end
    end

    module Numbers
      def random_number(*)
        Chance.drawn("SecureRandom.random_number")
        super
      end

      def rand(*)
        Chance.drawn("SecureRandom.rand")
        super
      end
    end
  end
end
