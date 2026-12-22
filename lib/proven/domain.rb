# frozen_string_literal: true

module Proven
  # The values one action argument can take. A domain is always finite, and is
  # listed again in every state (so "every account" means the accounts that exist
  # in that state).
  class Domain
    def self.build(action, name, spec)
      what = "행동 #{action}의 인자 #{name}"
      case spec
      when Range
        begin
          values = spec.to_a
        rescue RangeError, TypeError
          raise DefinitionError, "#{what}: 끝이 없는 범위는 모든 값을 실행해 볼 수 없습니다. 끝을 정해 주세요."
        end
        new(what, spec.inspect, fixed: values)
      when Array
        new(what, "{#{spec.map(&:inspect).join(", ")}}", fixed: spec)
      when Proc
        new(what, "(블록이 고른 값)", block: spec)
      when Class
        unless spec < ActiveRecord::Base
          raise DefinitionError, "#{what}: 클래스는 Active Record 모델만 쓸 수 있습니다(#{spec})."
        end
        new(what, "모든 #{spec.name}", relation: spec.all)
      else
        if spec.is_a?(ActiveRecord::Relation)
          new(what, "#{spec.klass.name} 일부", relation: spec)
        else
          new(what, spec.inspect, fixed: [spec])
        end
      end
    end

    attr_reader :description

    def initialize(what, description, fixed: nil, relation: nil, block: nil)
      @what = what
      @description = description
      @fixed = fixed&.map { |value| Values.encode(value, what) }&.uniq
      @relation = relation
      @block = block
    end

    # The encoded values this argument can take in the current state. +bound+ holds
    # the arguments already chosen to its left, for blocks that depend on them.
    def values(context, bound)
      return @fixed if @fixed

      listed =
        if @relation
          relation = @relation.spawn
          relation = relation.order(relation.klass.primary_key) if relation.order_values.empty? && relation.klass.primary_key
          relation.to_a
        else
          wanted = @block.parameters.filter_map { |kind, name| name if %i[keyreq key].include?(kind) }
          result = context.instance_exec(**bound.slice(*wanted).transform_values { |encoded| Values.decode(encoded) }, &@block)
          result = result.to_a if result.respond_to?(:to_a) && !result.is_a?(Array)
          unless result.is_a?(Array)
            raise DefinitionError, "#{@what}: 블록은 값의 목록을 돌려줘야 합니다(받은 것: #{result.class})."
          end
          result
        end
      listed.map { |value| Values.encode(value, @what) }.uniq
    end
  end
end
