# frozen_string_literal: true

require "date"

module Proven
  # Action arguments and a proof's instance variables are stored as plain data,
  # never as live objects: a record is remembered as "which record" and read again
  # from the database whenever it is needed. That is what lets a step be run again
  # later, in a fresh database, by another process.
  module Values
    ALLOWED = "레코드, 정수, 실수, 문자열, 심볼, true/false/nil, 시각(Time), 날짜(Date)와 그것들의 배열·해시만 쓸 수 있습니다."

    module_function

    def encode(value, what)
      case value
      when nil, true, false, Integer then value
      when String then value.frozen? ? value : value.dup.freeze
      when Float
        raise DefinitionError, "#{what}: NaN/Infinity는 쓸 수 없습니다." unless value.finite?
        value
      when Symbol then { "symbol" => value.to_s }
      when Array then value.map { |item| encode(item, what) }
      when Hash
        unless value.instance_of?(Hash)
          raise DefinitionError, "#{what}: #{value.class} 값은 쓸 수 없습니다(보통의 Hash로 바꿔 주세요). #{ALLOWED}"
        end
        { "hash" => value.map { |key, item| [encode(key, what), encode(item, what)] } }
      when Time, ActiveSupport::TimeWithZone then encode_time(value, what)
      else
        if value.is_a?(ActiveRecord::Base)
          encode_record(value, what)
        elsif value.instance_of?(Date)
          { "date" => value.iso8601 }
        else
          raise DefinitionError, "#{what}: #{value.class} 값은 쓸 수 없습니다. #{ALLOWED}"
        end
      end
    end

    # A record is remembered by the class its table belongs to (so that a row whose
    # STI type changes is still found) and its primary key. A record that has been
    # destroyed is remembered as nothing: that is what reading it again would give.
    def encode_record(record, what)
      return nil if record.destroyed?

      id = record.id
      unless record.persisted? && record.class.primary_key.is_a?(String) && (id.is_a?(Integer) || id.is_a?(String))
        raise DefinitionError, "#{what}: 저장된 레코드만 쓸 수 있습니다(#{record.class.name}, id=#{id.inspect})."
      end

      { "record" => record.class.base_class.name, "id" => id }
    end

    # An instant, to the nanosecond, with the zone it was expressed in.
    def encode_time(time, what)
      nanoseconds = time.to_r * 1_000_000_000
      raise DefinitionError, "#{what}: 나노초보다 잘게 쪼개진 시각은 쓸 수 없습니다." unless nanoseconds.denominator == 1

      if time.is_a?(ActiveSupport::TimeWithZone)
        { "time" => nanoseconds.to_i, "zone" => time.time_zone.name }
      else
        { "time" => nanoseconds.to_i, "offset" => time.utc? ? "UTC" : time.utc_offset }
      end
    end

    # Records come back freshly loaded, whatever default scope the model has. For a
    # record whose row is gone, the block decides what to hand over (nil without one).
    def decode(encoded, &gone)
      case encoded
      when Array then encoded.map { |item| decode(item, &gone) }
      when Hash
        if encoded.key?("symbol") then encoded["symbol"].to_sym
        elsif encoded.key?("hash") then encoded["hash"].to_h { |key, item| [decode(key, &gone), decode(item, &gone)] }
        elsif encoded.key?("date") then Date.iso8601(encoded["date"])
        elsif encoded.key?("time") then decode_time(encoded)
        else
          record = find(encoded.fetch("record").constantize, encoded.fetch("id"))
          record.nil? && gone ? gone.call(encoded) : record
        end
      when String then encoded.dup
      else encoded
      end
    end

    def decode_time(encoded)
      seconds, nanoseconds = encoded["time"].divmod(1_000_000_000)
      if encoded.key?("zone")
        Time.at(seconds, nanoseconds, :nsec).utc.in_time_zone(encoded["zone"])
      elsif encoded["offset"] == "UTC"
        Time.at(seconds, nanoseconds, :nsec).utc
      else
        Time.at(seconds, nanoseconds, :nsec, in: encoded["offset"])
      end
    end

    # The same data with every record that no longer exists replaced by nil.
    def settle(encoded)
      case encoded
      when Array then encoded.map { |item| settle(item) }
      when Hash
        if encoded.key?("hash") then { "hash" => encoded["hash"].map { |key, item| [settle(key), settle(item)] } }
        elsif encoded.key?("record") then find(encoded["record"].constantize, encoded["id"]) && encoded
        else encoded
        end
      else encoded
      end
    end

    # True if the data names a record anywhere.
    def records?(encoded)
      case encoded
      when Array then encoded.any? { |item| records?(item) }
      when Hash
        encoded.key?("record") || (encoded.key?("hash") && encoded["hash"].any? { |pair| records?(pair) })
      else false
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
        if encoded.key?("symbol") then ":#{encoded["symbol"]}"
        elsif encoded.key?("hash") then "{#{encoded["hash"].map { |key, item| "#{show(key)} => #{show(item)}" }.join(", ")}}"
        elsif encoded.key?("date") then encoded["date"]
        elsif encoded.key?("time") then decode_time(encoded).utc.strftime("%Y-%m-%d %H:%M:%S.%6N UTC").sub(".000000", "")
        else "#{encoded["record"]}##{encoded["id"]}"
        end
      else
        encoded.inspect
      end
    end
  end
end
