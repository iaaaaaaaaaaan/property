# frozen_string_literal: true

require "minitest/assertions"
require "active_support/test_case" # runs the hooks Rails keeps for its own tests
require "active_support/testing/assertions"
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
    Property = Struct.new(:kind, :description, :block)

    Definition = Struct.new(:setups, :actions, :properties, :budget, :clock) do
      def copy
        Definition.new(setups.dup, actions.dup, properties.dup, budget.dup, clock)
      end

      def action(name)
        actions.find { |action| action.name == name } or raise EngineError, "행동 #{name}을 찾을 수 없습니다."
      end

      def of(kind)
        properties.select { |property| property.kind == kind }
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

    include AssertionCount
    include Minitest::Assertions
    include ActiveSupport::Testing::Assertions
    include ActionDispatch::Integration::Runner

    # Instance variables the helpers above set on their own; never part of a proof's state.
    FRAMEWORK_VARIABLES = %i[
      @assertions @integration_session @app @root_session @controller @request @response @html_document
    ].freeze

    class << self
      def definition
        @definition ||=
          if superclass.respond_to?(:definition)
            superclass.definition.copy
          else
            Definition.new([], [], [], {}, nil)
          end
      end

      # How the world starts. Runs against an empty database, like a test's setup.
      def setup(&block)
        raise DefinitionError, "setup에는 블록이 필요합니다." unless block

        definition.setups << block
      end

      # Something that can happen. Each keyword names an argument and the values it
      # can take; the block is run for every combination, in every reachable state.
      def action(name, **domains, &block)
        name = name.to_sym
        raise DefinitionError, "행동 #{name}에는 블록이 필요합니다." unless block
        raise DefinitionError, "행동 #{name}이 두 번 정의되었습니다." if definition.actions.any? { |action| action.name == name }

        built = domains.to_h { |argument, spec| [argument, Domain.build(name, argument, spec)] }
        definition.actions << Action.new(name, built, block)
      end

      # Must be true in every state the world can reach.
      def always(description, &block)
        property(:always, description, block)
      end

      # Must be true in at least one state the world can reach.
      def sometimes(description, &block)
        property(:sometimes, description, block)
      end

      # Limits the world: states where the block is false are neither explored nor
      # checked. A verdict that depended on such a limit says so.
      def bound(description, &block)
        property(:bound, description, block)
      end

      # Stop exploring after this many states or seconds; the verdict is then "모름".
      def budget(states: nil, seconds: nil)
        definition.budget[:states] = Integer(states) if states
        definition.budget[:seconds] = Float(seconds) if seconds
      end

      # The instant the clock stands at. Defaults to the moment the run starts.
      def clock(time)
        definition.clock = time
      end

      def runnable?
        definition.properties.any? { |property| property.kind != :bound } || definition.actions.any?
      end

      def source_file
        file, = Object.const_source_location(name) if name
        file
      end

      private
        def property(kind, description, block)
          description = description.to_s.strip
          raise DefinitionError, "#{kind}에는 설명이 필요합니다." if description.empty?
          raise DefinitionError, "#{kind} #{description.inspect}에는 블록이 필요합니다." unless block
          if definition.properties.any? { |existing| existing.kind == kind && existing.description == description }
            raise DefinitionError, "#{kind} #{description.inspect}이 두 번 정의되었습니다."
          end

          definition.properties << Property.new(kind, description, block)
        end
    end

    def app
      ::Rails.application
    end

    # Moves the clock, as in a Rails test. Only meaningful inside setup and actions.
    def travel(duration)
      travel_to(Time.now + duration)
    end

    def travel_to(time)
      Runtime.current.clock.set(time)
    end
  end
end
