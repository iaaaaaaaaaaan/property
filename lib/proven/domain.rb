# frozen_string_literal: true

module Proven
  # The values one action argument can take. A domain is always finite, and is
  # listed again in every state (so "every account" means the accounts that exist
  # in that state).
  class Domain
    # More values than this for one argument cannot be meant to be run one by one.
    LIMIT = 10_000

    # +timed+: where the clock was read while the arguments were being written
    # down ("file:line"), if it was.
    def self.build(action, name, spec, timed: nil)
      what = "행동 #{action}의 인자 #{name}"
      if timed && !spec.is_a?(Proc) && !spec.is_a?(Class)
        raise DefinitionError,
          "#{what}: 인자를 적은 곳(#{timed})에서 시계를 읽었습니다(Time.current나 Date.current, 2.days.ago 같은 것이 든 스코프나 값). " \
          "인자는 증명 파일을 읽을 때 한 번 정해지므로 그때의 시각이 그대로 남고, travel로 시간이 흐른 뒤에도 '파일을 읽던 때'를 기준으로 " \
          "고르게 됩니다. 상태마다 그 순간의 시각으로 고르도록, 지금 적은 식을 그대로 -> { } 안에 넣으세요: #{name}: -> { 지금 적은 식 }."
      end

      case spec
      when Range
        if spec.end.nil? || spec.begin.nil?
          raise DefinitionError, "#{what}: 끝이 없는 범위는 모든 값을 실행해 볼 수 없습니다. 끝을 정해 주세요."
        end
        begin
          values = spec.first(LIMIT + 1)
        rescue RangeError, TypeError
          raise DefinitionError, "#{what}: #{spec.inspect}은(는) 값을 하나씩 셀 수 없는 범위입니다. 정수 범위나 값의 목록을 써 주세요."
        end
        if values.size > LIMIT
          raise DefinitionError, "#{what}: 값이 #{LIMIT}개를 넘습니다. 모든 값을 실행해 볼 수 있을 만큼 범위를 좁혀 주세요."
        end
        new(what, spec.inspect, fixed: values)
      when Array
        new(what, nil, fixed: spec)
      when Proc
        new(what, "(블록이 고른 값)", block: spec)
      when Class
        unless spec < ActiveRecord::Base
          raise DefinitionError, "#{what}: 클래스는 Active Record 모델만 쓸 수 있습니다(#{spec})."
        end
        new(what, "모든 #{spec.name}", model: spec)
      else
        if spec.is_a?(ActiveRecord::Relation)
          new(what, "#{spec.klass.name} 일부", relation: spec)
        else
          new(what, spec.inspect, fixed: [spec])
        end
      end
    end

    attr_reader :description

    # The model this argument takes its records from, if it takes records.
    def record_class
      @model || @relation&.klass
    end

    # True if what this argument can take hangs on more than a value being there:
    # on the conditions of a scope, or on whatever a block reads. (A value from a
    # list is there in every state; a record of a model is there if it exists.)
    def conditional?
      !@fixed && !@model
    end

    # +model+: every record of the class, asked for anew in every state - a default
    # scope that reads the clock (or Current) answers for that moment. +relation+: a
    # scope that was built when the proof file was read; its conditions are what
    # they were then, and it is only its rows that are read anew.
    def initialize(what, description, fixed: nil, relation: nil, model: nil, block: nil)
      @what = what
      @fixed = fixed && distinct(fixed.map { |value| Values.encode(value, what) })
      @description = description || "{#{@fixed.map { |value| Values.show(value) }.join(", ")}}"
      @relation = relation
      @model = model
      @block = block
    end

    # The encoded values this argument can take in the current state. +bound+ holds
    # the arguments already chosen to its left, for blocks that depend on them.
    def values(context, bound)
      return @fixed if @fixed

      listed =
        if @relation || @model
          relation = @model ? @model.all : @relation.spawn
          relation = relation.order(relation.klass.primary_key) if relation.order_values.empty? && relation.klass.primary_key
          relation.to_a
        else
          wanted = @block.parameters.filter_map { |kind, name| name if %i[keyreq key].include?(kind) }
          result = context.instance_exec(**bound.slice(*wanted).transform_values { |encoded| Values.decode(encoded) }, &@block)
          if result.nil?
            raise DefinitionError, "#{@what}: 블록이 nil을 돌려주었습니다. 값의 목록을 돌려줘야 합니다(고를 값이 없으면 [])."
          end
          result = result.to_a if result.respond_to?(:to_a) && !result.is_a?(Array)
          unless result.is_a?(Array)
            raise DefinitionError, "#{@what}: 블록은 값의 목록을 돌려줘야 합니다(받은 것: #{result.class})."
          end
          result
        end
      distinct(listed.map { |value| Values.encode(value, @what) })
    end

    private
      # Values that are the same value, not merely equal: 0.0 and -0.0 are two.
      def distinct(values)
        values.uniq { |value| Values.exact(value) }
      end
  end
end
