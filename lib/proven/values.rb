# frozen_string_literal: true

require "date"
require "set"
require "bigdecimal"

module Proven
  # Action arguments and a proof's instance variables are stored as plain data,
  # never as live objects: a record is remembered as "which record" and read again
  # from the database whenever it is needed. That is what lets a step be run again
  # later, in a fresh database, by another process.
  module Values
    ALLOWED = "레코드, 수(정수, 실수, 소수 BigDecimal, 유리수), 문자열, 심볼, true/false/nil, 시각(Time), 날짜(Date), 기간(15.minutes)과 " \
      "그것들의 배열·해시만 쓸 수 있습니다."

    # Raised for something a step property read that cannot be held on to.
    class NotPlain < StandardError; end

    PLAIN = "수, 문자열, 심볼, true/false/nil, 시각, 날짜, 기간과 그것들의 배열·해시·Set을 돌려주세요."

    module_function

    # A string that is the same for two pieces of plain data exactly when they are
    # the same data: the same types holding the same content in the same order.
    # 1 is not 1.0, 0.0 is not -0.0, a text is not a blob of the same bytes.
    #
    # Marshal.dump alone does not do. It writes the second mention of one object as
    # a pointer to the first, so two equal values come out different whenever one
    # of them uses one String object in two places and the other, after a copy,
    # does not. (Rails 8.1 does exactly that in the arguments of a mailer job.)
    def exact(value)
      write(value, String.new(capacity: 128, encoding: Encoding::BINARY))
    end

    def write(value, out)
      case value
      when nil then out << "n"
      when true then out << "t"
      when false then out << "f"
      when Integer then out << "i" << value.to_s << ";"
      when Float then out << "d" << [value].pack("G")
      when Symbol then write_text(value.name, "y", out)
      else
        if value.instance_of?(String) && value.instance_variables.empty?
          write_text(value, "s", out)
        elsif value.instance_of?(Array)
          out << "[" << value.size.to_s << ":"
          value.each { |item| write(item, out) }
        elsif value.instance_of?(Hash) && value.default.nil? && value.default_proc.nil? && !value.compare_by_identity?
          out << "{" << value.size.to_s << ":"
          value.each_pair do |key, item|
            write(key, out)
            write(item, out)
          end
        else
          # Anything else is told apart the way Marshal tells it apart.
          blob = Marshal.dump(value)
          out << "o" << blob.bytesize.to_s << ":" << blob
        end
      end
      out
    end

    # A copy of what a step property read, sharing nothing with the original: it
    # has to stay what it was while the world moves on, and whatever a block does
    # to it must not reach the next block that is handed it.
    #
    # A record does not stay what it was. Read again, or asked for something it is
    # related to, it answers from the database as it is by then - after the step.
    def plain(value)
      case value
      when nil, true, false, Integer, Float, Symbol, Rational, BigDecimal, Time, ActiveSupport::TimeWithZone then value
      when String then String.new(value)
      when Array then value.map { |item| plain(item) }
      when Set then Set.new(value.map { |item| plain(item) })
      else
        if value.instance_of?(Hash) && value.default_proc.nil? && !value.compare_by_identity?
          # (A hash that counts - Hash.new(0) - keeps the answer it gives for a key
          # it does not hold.)
          value.each_with_object(Hash.new(plain(value.default))) { |(key, item), copy| copy[plain(key)] = plain(item) }
        elsif value.is_a?(Hash)
          raise NotPlain,
            "걸음 전후에 읽는 값으로 #{value.instance_of?(Hash) ? "블록으로 기본값을 만드는 Hash(Hash.new { ... })나 compare_by_identity인 Hash" : value.class}" \
            "#{value.instance_of?(Hash) ? "는" : " 값은"} 쓸 수 없습니다. 키와 값만 담은 보통의 Hash로 바꿔 돌려주세요(예: 끝에 .to_a.to_h)."
        elsif value.instance_of?(Date) || ActiveSupport::Duration === value
          value
        elsif value.is_a?(ActiveRecord::Base)
          model = value.class
          column = (model.column_names - [model.primary_key, "created_at", "updated_at"]).first
          raise NotPlain,
            "걸음 전후에 읽는 값으로 레코드(#{model.name})를 돌려주었습니다. 레코드는 걸음 뒤에 다시 읽으면 걸음 뒤의 값을 보여 주므로 " \
            "'걸음 전의 값'으로 남지 않습니다. 견줄 값을 꺼내서 돌려주세요" \
            "(예: #{model.name}.pluck(:#{model.primary_key}, :#{column || "..."}).to_h)."
        elsif value.is_a?(ActiveRecord::Relation)
          raise NotPlain,
            "걸음 전후에 읽는 값으로 아직 읽지 않은 질의(#{value.klass.name}의 Relation)를 돌려주었습니다. 질의는 쓸 때 읽히므로 " \
            "'걸음 전의 값'으로 남지 않습니다. 값을 꺼내서 돌려주세요(.ids, .pluck(...), .count, .sum(...))."
        else
          raise NotPlain, "걸음 전후에 읽는 값으로 #{value.class} 값은 쓸 수 없습니다. #{PLAIN}"
        end
      end
    end

    def write_text(string, tag, out)
      out << tag << string.encoding.name << ":" << string.bytesize.to_s << ":" << string.b
    end

    def encode(value, what)
      case value
      when nil, true, false, Integer then value
      when String then value.frozen? ? value : value.dup.freeze
      when Float
        raise DefinitionError, "#{what}: NaN/Infinity는 쓸 수 없습니다." unless value.finite?
        value
      when Symbol then { "symbol" => value.to_s }
      when BigDecimal
        raise DefinitionError, "#{what}: NaN/Infinity는 쓸 수 없습니다." unless value.finite?
        # (Written the way Rails writes a decimal: the same text for the same number.)
        { "decimal" => value.to_s("F") }
      when Rational then { "rational" => value.to_s }
      # (Module#=== and not is_a?: a Duration says it is whatever its number is.)
      #
      # A duration is its number of seconds, its parts and whether its length
      # depends on the calendar, and all three are carried as they are. The text
      # ISO 8601 has for a duration cannot say them: a third of a day is 28,800
      # seconds with no parts and would come back as nothing at all, a number that
      # is a fraction or very small is not read back, a decimal comes back a float.
      when ActiveSupport::Duration
        { "duration" => { "value" => encode(value.value, what), "variable" => value.variable?,
                          "parts" => value.parts.map { |unit, amount| [unit.to_s, encode(amount, what)] } } }
      when Array
        unless value.instance_of?(Array)
          raise DefinitionError, "#{what}: #{value.class} 값은 쓸 수 없습니다(.to_a로 보통의 배열로 바꿔 주세요). #{ALLOWED}"
        end
        value.map { |item| encode(item, what) }
      when Hash
        unless value.instance_of?(Hash)
          raise DefinitionError, "#{what}: #{value.class} 값은 쓸 수 없습니다(보통의 Hash로 바꿔 주세요). #{ALLOWED}"
        end
        # Only the pairs are carried. A Hash that answers for keys it does not hold
        # would answer differently in the next block.
        unless value.default.nil? && value.default_proc.nil? && !value.compare_by_identity?
          raise DefinitionError,
            "#{what}: 기본값이 있는 Hash(Hash.new(0), Hash.new { ... })나 compare_by_identity인 Hash는 쓸 수 없습니다. " \
            "다음 블록에는 키와 값만 전달되어, 없는 키를 물었을 때의 답이 달라집니다. 보통의 Hash에 값을 직접 넣어 주세요."
        end
        { "hash" => value.map { |key, item| [encode(key, what), encode(item, what)] } }
      when Time, ActiveSupport::TimeWithZone then encode_time(value, what)
      else
        if value.is_a?(ActiveRecord::Base)
          encode_record(value, what)
        elsif value.instance_of?(Date)
          # (Written as its day in the calendar everybody uses. A date that was
          # told to count by another calendar would come back as another day.)
          unless value.start == Date::ITALY
            raise DefinitionError, "#{what}: 달력이 바뀐 날(start)을 따로 준 Date는 쓸 수 없습니다. Date.new(년, 월, 일)로 만든 날짜를 쓰세요."
          end
          { "date" => value.iso8601 }
        elsif value.is_a?(Proven::Proof)
          raise DefinitionError,
            "#{what}: open_session으로 연 두 번째 브라우저는 다음 블록으로 넘길 수 없습니다. 블록 사이에 이어지는 브라우저는 하나뿐입니다. " \
            "두 번째 브라우저는 그것을 여는 블록 안에서만 쓰세요."
        elsif value.is_a?(ActiveRecord::Relation)
          raise DefinitionError,
            "#{what}: 아직 읽지 않은 질의(#{value.klass.name}의 Relation)는 쓸 수 없습니다. 지금 있는 행들을 담으려면 .to_a를 붙이고" \
            "(레코드의 배열은 쓸 수 있습니다), 쓸 때마다 다시 읽으려면 증명 클래스에 메서드로 정의하세요(def admins = User.where(admin: true))."
        else
          instead =
            case value
            when Set then " Set은 배열로 바꿔 담고(.to_a), 쓸 때 다시 만드세요(.to_set)."
            when Range then " 범위는 양 끝을 따로 담으세요."
            else ""
            end
          raise DefinitionError, "#{what}: #{value.class} 값은 쓸 수 없습니다. #{ALLOWED}#{instead}"
        end
      end
    end

    # A record is remembered by the class its table belongs to (so that a row whose
    # STI type changes is still found) and its primary key. A record that has been
    # destroyed is remembered as nothing: that is what reading it again would give.
    def encode_record(record, what)
      return nil if record.destroyed?

      id = record.id
      key = record.class.primary_key
      unless key.is_a?(String)
        raise DefinitionError,
          "#{what}: 기본 키가 열 하나인 모델의 레코드만 쓸 수 있습니다(#{record.class.name}의 기본 키: #{key.inspect}). " \
          "Proven은 레코드를 '모델과 id'로 기억했다가 그 상태에서 다시 읽는데, 여러 열로 된 기본 키와 기본 키가 없는 표는 아직 다루지 못합니다. " \
          "키의 값(예: [seat.event_id, seat.number])을 인자로 넘기고 블록 안에서 찾아 쓰세요."
      end
      unless record.persisted? && (id.is_a?(Integer) || id.is_a?(String))
        raise DefinitionError, "#{what}: 저장된 레코드만 쓸 수 있습니다(#{record.class.name}, id=#{id.inspect})."
      end

      { "record" => record.class.base_class.name, "id" => id }
    end

    # An instant, to the nanosecond, with the zone it was expressed in.
    #
    # The zone is carried as what it is, not as how far it happened to be from UTC
    # at that instant: a time that knows its zone moves by the calendar ("six
    # months later, same hour"), across a change to summer time too, and a time
    # that only knows "five hours behind" lands an hour off. So a Time of the
    # machine's zone comes back as one, and a Time that was given a zone of Rails
    # or of TZInfo comes back with that zone.
    def encode_time(time, what)
      nanoseconds = time.to_r * 1_000_000_000
      raise DefinitionError, "#{what}: 나노초보다 잘게 쪼개진 시각은 쓸 수 없습니다." unless nanoseconds.denominator == 1

      if time.is_a?(ActiveSupport::TimeWithZone) then { "time" => nanoseconds.to_i, "zone" => time.time_zone.name }
      elsif time.utc? then { "time" => nanoseconds.to_i, "offset" => "UTC" }
      else
        zone = time.zone
        offset =
          case zone
          when nil then time.utc_offset
          when String then "local"
          when ActiveSupport::TimeZone then ["zone", zone.name]
          else
            unless defined?(TZInfo::Timezone) && zone.is_a?(TZInfo::Timezone)
              raise DefinitionError,
                "#{what}: 시간대 객체(#{zone.class})가 붙은 시각은 쓸 수 없습니다. Time.current나 in_time_zone으로 만든 시각을 쓰세요."
            end
            ["tzinfo", zone.identifier]
          end
        { "time" => nanoseconds.to_i, "offset" => offset }
      end
    end

    # The places in +variables+ ({ name => value }, as a block left them) that
    # hold one and the same array, hash or string: [[place, place, ...], ...]. A
    # place is the name of the variable and then the positions that lead down to
    # the object (the index in an array, the position of the pair in a hash).
    #
    # Every place is written down and made again by itself, so the next block
    # would be handed a copy in each of them, and what it appends through one name
    # would not show through the other, as it does in a test. With this, #relink
    # makes them one object again.
    def aliases(variables, what)
      seen = {}.compare_by_identity
      inside = {}.compare_by_identity
      visit = lambda do |value, place|
        container = value.instance_of?(Array) || value.instance_of?(Hash)
        next unless container || (value.instance_of?(String) && !value.frozen?)
        raise DefinitionError, "#{what}: 자기 자신을 담고 있는 배열이나 해시는 쓸 수 없습니다." if inside[value]

        places = (seen[value] ||= [])
        places << place
        next unless container && places.size == 1

        inside[value] = true
        (value.instance_of?(Array) ? value : value.values).each_with_index { |item, index| visit.call(item, place + [index]) }
        inside.delete(value)
      end
      variables.each { |name, value| visit.call(value, [name.to_s]) }
      seen.each_value.select { |places| places.size > 1 }
    end

    # Puts the object at the first place of each group into the other places of
    # the group. +fetch+ reads a variable by its name, +store+ writes one.
    def relink(groups, fetch, store)
      groups.each do |first, *others|
        shared = dig(fetch, first)
        others.each do |place|
          next store.call(place.first, shared) if place.size == 1

          holder = dig(fetch, place[0..-2])
          holder.instance_of?(Array) ? holder[place.last] = shared : holder[holder.keys[place.last]] = shared
        end
      end
    end

    def dig(fetch, place)
      place.drop(1).reduce(fetch.call(place.first)) { |value, index| value.instance_of?(Array) ? value[index] : value.values[index] }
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
        elsif encoded.key?("decimal") then BigDecimal(encoded["decimal"])
        elsif encoded.key?("rational") then Rational(encoded["rational"])
        elsif encoded.key?("duration") then decode_duration(encoded["duration"])
        else
          record = find(encoded.fetch("record").constantize, encoded.fetch("id"))
          record.nil? && gone ? gone.call(encoded) : record
        end
      when String then encoded.dup
      else encoded
      end
    end

    def decode_duration(told)
      parts = told["parts"].to_h { |unit, amount| [unit.to_sym, decode(amount)] }
      ActiveSupport::Duration.new(decode(told["value"]), parts, told["variable"])
    end

    def decode_time(encoded)
      seconds, nanoseconds = encoded["time"].divmod(1_000_000_000)
      return Time.at(seconds, nanoseconds, :nsec).utc.in_time_zone(encoded["zone"]) if encoded.key?("zone")

      case (offset = encoded["offset"])
      when "UTC" then Time.at(seconds, nanoseconds, :nsec).utc
      when "local" then Time.at(seconds, nanoseconds, :nsec)
      when Array
        Time.at(seconds, nanoseconds, :nsec, in: offset.first == "zone" ? ActiveSupport::TimeZone[offset.last] : TZInfo::Timezone.get(offset.last))
      else Time.at(seconds, nanoseconds, :nsec, in: offset)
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
          value = argument.fetch("value", argument.except("_aj_serialized"))
          (value.is_a?(String) ? Timeline.whole(value) : value).inspect
        else
          pairs = argument.reject { |key, _| key.to_s.start_with?("_aj_") }
          "{#{pairs.map { |key, value| "#{key}: #{show_job_argument(value)}" }.join(", ")}}"
        end
      when String then Timeline.whole(argument).inspect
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
        elsif encoded.key?("decimal") then encoded["decimal"]
        elsif encoded.key?("rational") then encoded["rational"]
        elsif encoded.key?("duration") then decode_duration(encoded["duration"]).inspect
        else "#{encoded["record"]}##{encoded["id"]}"
        end
      else
        encoded.inspect
      end
    end
  end
end
