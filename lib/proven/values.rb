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

    def encode_record(record, what)
      id = record.id
      unless record.persisted? && record.class.primary_key.is_a?(String) && (id.is_a?(Integer) || id.is_a?(String))
        raise DefinitionError, "#{what}: 저장된 레코드만 쓸 수 있습니다(#{record.class.name}, id=#{id.inspect})."
      end

      { "record" => record.class.name, "id" => id }
    end

    # Records come back freshly loaded. A record that no longer exists is nil.
    def decode(encoded)
      case encoded
      when Array then encoded.map { |item| decode(item) }
      when Hash
        if encoded.key?("symbol")
          encoded["symbol"].to_sym
        else
          model = encoded.fetch("record").constantize
          model.find_by(model.primary_key => encoded.fetch("id"))
        end
      else
        encoded.frozen? || !encoded.is_a?(String) ? encoded : encoded.dup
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
