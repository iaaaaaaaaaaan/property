# frozen_string_literal: true

module Proven
  # Action arguments and setup variables are stored as plain data, never as live
  # objects: a record is remembered as "which record" and read again from the
  # database whenever it is needed. That is what lets a step be run again later, in
  # a fresh database, by another process.
  module Values
    module_function

    def encode(value, what)
      case value
      when nil, true, false, Integer, String then value
      when Float
        raise DefinitionError, "#{what}: NaN/Infinity는 쓸 수 없습니다." unless value.finite?
        value
      when Symbol then { "symbol" => value.to_s }
      when Array then value.map { |item| encode(item, what) }
      else
        if value.is_a?(ActiveRecord::Base)
          encode_record(value, what)
        else
          raise DefinitionError,
            "#{what}: #{value.class} 값은 쓸 수 없습니다. 레코드, 정수, 실수, 문자열, 심볼, true/false/nil과 그 배열만 쓸 수 있습니다."
        end
      end
    end

    # A record is remembered by the class its table belongs to (so that a row whose
    # STI type changes is still found) and its primary key.
    def encode_record(record, what)
      id = record.id
      unless record.persisted? && record.class.primary_key.is_a?(String) && (id.is_a?(Integer) || id.is_a?(String))
        raise DefinitionError, "#{what}: 저장된 레코드만 쓸 수 있습니다(#{record.class.name}, id=#{id.inspect})."
      end

      { "record" => record.class.base_class.name, "id" => id }
    end

    # Records come back freshly loaded, whatever default scope the model has. For a
    # record whose row is gone, the block decides what to hand over (nil without one).
    def decode(encoded, &gone)
      case encoded
      when Array then encoded.map { |item| decode(item, &gone) }
      when Hash
        if encoded.key?("symbol")
          encoded["symbol"].to_sym
        else
          record = find(encoded.fetch("record").constantize, encoded.fetch("id"))
          record.nil? && gone ? gone.call(encoded) : record
        end
      else
        encoded.frozen? || !encoded.is_a?(String) ? encoded : encoded.dup
      end
    end

    # Reads one row by its primary key, whatever default scope the model has. A model
    # without a default scope is read with plain find_by, which is the same query but
    # one Rails keeps prepared (this runs for every record of every step).
    def find(model, id)
      if model.default_scopes.empty?
        model.find_by(model.primary_key => id)
      else
        model.unscoped.find_by(model.primary_key => id)
      end
    end

    # An argument of a waiting job, as Active Job wrote it down for the queue.
    def show_job_argument(argument)
      case argument
      when Array then "[#{argument.map { |item| show_job_argument(item) }.join(", ")}]"
      when Hash
        if argument.key?("_aj_globalid")
          argument["_aj_globalid"].to_s.split("/").last(2).join("#")
        elsif argument.key?("_aj_serialized")
          argument.fetch("value", argument.except("_aj_serialized")).inspect
        else
          pairs = argument.reject { |key, _| key.to_s.start_with?("_aj_") }
          "{#{pairs.map { |key, value| "#{key}: #{show_job_argument(value)}" }.join(", ")}}"
        end
      else
        argument.inspect
      end
    end

    def show(encoded)
      case encoded
      when Array then "[#{encoded.map { |item| show(item) }.join(", ")}]"
      when Hash
        encoded.key?("symbol") ? ":#{encoded["symbol"]}" : "#{encoded["record"]}##{encoded["id"]}"
      else
        encoded.inspect
      end
    end
  end
end
