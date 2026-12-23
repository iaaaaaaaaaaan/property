# frozen_string_literal: true

module Proven
  # A door is a method of Proven's own that stands where one of Ruby's stood, so
  # that whoever passes is seen: at the clock (Time.now, sleep, the operating
  # system's clock, another program being run) and at chance (rand, sample).
  #
  # A door stands at the bottom. It takes the place of Ruby's method in the table
  # of the very class that has it, once, before the app is booted, and stays
  # there for as long as the process lives: it is never taken down and put up
  # again. Whatever the app or a gem does with the method after that, it does to
  # the door - hold it (Time.method(:now)), alias it, chain a method of its own
  # onto it the old way (alias_method :now_without_x, :now), put a module in
  # front of the class (prepend) - and all of that goes on working as it was
  # written, on top of the door: the app that is run is the app with everything
  # it has put on its clock.
  #
  # The door is not a module put in front of the class: an alias taken of such a
  # module's method and the method itself would call each other for ever. And
  # Ruby's method is not taken by its name: with a module in front of the class
  # the name finds the module's method. It is taken from the class's own table.
  #
  # A door is written out (def), not made from a block: a method made from a
  # block cannot be called in any Ractor but the one that made it. In another
  # Ractor a door does nothing but call Ruby's method - what Proven keeps is not
  # for other Ractors to read.
  module Doors
    # What the keeper of a door answers when the call is not its to answer: the
    # method that was there answers then.
    PASS = Object.new.freeze

    # What a door that takes nothing hands its keeper as arguments and options.
    # (Named from the doors themselves, which stand in other classes.)
    NONE = [].freeze
    NO_OPTIONS = {}.freeze

    class << self
      # Puts a door where +owner+ answers +name+, unless one stands there already.
      #
      # +heard+ is what the door does on the way (Ruby source). It runs in the main
      # Ractor only and sees the receiver (self) and what the method was called
      # with: arguments, options, block. It may return - then that is the answer.
      # If it does not, the method that was there answers: the owner's own, under
      # the name real(name), or the one the owner has from elsewhere (super).
      # Who may call the method stays as it was.
      def stand(owner, name, heard)
        @stood ||= {}
        key = [owner, name]
        return false if @stood[key]

        original = own(owner, name)
        hidden = owner.private_method_defined?(name)
        guarded = owner.protected_method_defined?(name)
        none = original ? original.arity.zero? : false
        taken = none ? "" : "*arguments, **options, &block"
        if original
          under = real(name)
          owner.send(:define_method, under, original)
          owner.send(:private, under)
          call = under.match?(/\A\w+[!?]?\z/) ? "#{under}(#{taken})" : "__send__(#{under.inspect}#{", #{taken}" unless none})"
        else
          call = "super(#{taken})"
        end
        quietly do
          owner.class_eval(<<~RUBY, __FILE__, __LINE__ + 1)
            def #{name}(#{taken})
              if ::Ractor.current.equal?(::Ractor.main)
                #{"arguments = ::Proven::Doors::NONE; options = ::Proven::Doors::NO_OPTIONS; block = nil" if none}
                #{heard}
              end
              #{call}
            end
          RUBY
        end
        owner.send(:private, name) if hidden
        owner.send(:protected, name) if guarded
        @stood[key] = true
      end

      # The name under which the method that was there is kept (in the same class).
      def real(name)
        :"__proven_real_#{name}"
      end

      # The method +owner+ itself has under that name (whoever stands in front of
      # it); nil if it has the method from elsewhere.
      def own(owner, name)
        method = owner.instance_method(name)
        method = method.super_method until method.nil? || method.owner == owner
        method
      end

      # Is the method at +frame+ one that only passes the call to the door +name+
      # along: one of that very name, or one chained onto it under the names that
      # are the custom for it (now_with_mock_time, rand_without_logging)?
      def handing_on?(frame, name)
        label = frame.base_label.to_s
        label == name || (label.start_with?(name) && label.match?(/\A#{Regexp.escape(name.delete_suffix("!"))}_with(?:out)?_\w+[!?]?\z/))
      end

      private
        # Ruby warns, where it is asked to warn, that a method put in the place of
        # another discards the old one. These keep it.
        def quietly
          verbose = $VERBOSE
          $VERBOSE = nil
          yield
        ensure
          $VERBOSE = verbose
        end
    end
  end
end
