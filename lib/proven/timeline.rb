# frozen_string_literal: true

module Proven
  # Tells two states apart by the order their instants come in, not by the
  # instants themselves.
  #
  # The clock moves on by a microsecond every time the app reads it (see Clock),
  # so two rows written one after the other never share a time, just as in
  # production. But then the same rows, reached by two different roads, carry
  # different microseconds, and no state would ever be met twice. What an app
  # can tell from a time is which second it lies in and whether it comes before
  # or after another time; how many microseconds lie between two readings of the
  # clock means nothing (it is how often somebody happened to look). So every
  # time found in a state - in a row, in a waiting job, in a variable of the
  # proof, in a cookie - counts as its whole second plus the rank of its fraction
  # among all the fractions of that state.
  #
  # A fraction the clock cannot have handed out (it is larger than the number of
  # readings so far, or finer than a microsecond) was written down by somebody,
  # and stays what it is.
  module Timeline
    # "2027-01-01 10:00:00.000012" as Active Record writes it,
    # "2027-01-01T10:00:00.000012000Z" as Active Job and JSON do.
    TEXT = /\A(\d{4}-\d\d-\d\d[ T]\d\d:\d\d:\d\d)\.(\d{1,6})(0*)((?:Z|[+-]\d\d:?\d\d)?)\z/
    SHORTEST = "2027-01-01 10:00:00.1".bytesize
    LONGEST = "2027-01-01T10:00:00.000012000+09:00".bytesize + 6 # (and a few more zeros)
    MARK = "\u0000proven-time"
    NONE = {}.freeze

    # One piece of data with its times taken out. +skeleton+ is the data with every
    # time cut down to its second, +fractions+ are the microseconds that were cut
    # off, in the order they stand in the data. +tie+ (rows only): a column that
    # cannot hold a fraction, and a value two of its rows share.
    Profile = Struct.new(:skeleton, :fractions, :tie)

    module_function

    # [head, microseconds, tail] if +text+ is a time with a fraction of a second, no
    # finer than a microsecond. (A time on the whole second is left as it is.)
    def split(text)
      # (Most strings are no times, and some are no text at all: bytes that are not
      # valid in their encoding cannot be matched, and cannot be a time either.)
      return nil unless text.bytesize.between?(SHORTEST, LONGEST) && text.ascii_only?

      match = TEXT.match(text) or return nil
      fraction = match[2].ljust(6, "0").to_i
      fraction.zero? ? nil : [match[1], fraction, match[4]]
    end

    # +text+ without its fraction of a second, if it is a time that has one.
    def whole(text)
      head, _, tail = split(text)
      head ? "#{head}#{tail}" : text
    end

    # The profile of the rows of one table. +exact+ is the rows as one string (the
    # skeleton of rows that hold no fraction). +coarse+: { position in a row =>
    # column name } for the columns declared too coarse to hold microseconds.
    def of_rows(rows, exact, coarse = NONE)
      fractions = []
      bare = nil
      rows.each_with_index do |row, index|
        row.each_with_index do |cell, position|
          next unless cell.instance_of?(String)

          head, fraction, = split(cell)
          next unless head

          bare ||= rows.map(&:dup)
          bare[index][position] = head
          fractions << fraction
        end
      end
      Profile.new(bare ? Marshal.dump(bare).freeze : exact, fractions.freeze, tie(rows, coarse))
    end

    def tie(rows, coarse)
      coarse.each do |position, column|
        seen = {}
        rows.each do |row|
          value = row[position]
          next if value.nil?
          return [column, value].freeze if seen[value]

          seen[value] = true
        end
      end
      nil
    end

    # The profile of plain data (what Values.exact takes): strings that are times,
    # and the times Values.encode made, wherever they stand in it.
    def of(value)
      fractions = []
      Profile.new(Values.exact(strip(value, fractions)).freeze, fractions.freeze, nil)
    end

    def strip(value, fractions)
      case value
      when String
        head, fraction, tail = split(value)
        return value unless head

        fractions << fraction
        [MARK, head, tail]
      when Array then value.map { |item| strip(item, fractions) }
      when Hash
        if value.size == 2 && value["time"].is_a?(Integer) && (value.key?("zone") || value.key?("offset"))
          seconds, nanoseconds = value["time"].divmod(1_000_000_000)
          return value if nanoseconds.zero? || nanoseconds % 1000 != 0

          fractions << nanoseconds / 1000
          value.merge("time" => seconds * 1_000_000_000)
        else
          value.to_h { |key, item| [strip(key, fractions), strip(item, fractions)] }
        end
      else value
      end
    end

    # { microseconds => rank } over the fractions of all +profiles+.
    def ranks(profiles)
      profiles.flat_map(&:fractions).uniq.sort.each_with_index.to_h
    end

    # What +profile+ comes to in a state whose fractions rank as +ranks+ and whose
    # clock has been read +count+ times. Two pieces of data from two states with
    # the same key cannot be told apart by anything that only asks which second a
    # time lies in and which of two times is the earlier.
    def key(profile, ranks, count)
      return profile.skeleton if profile.fractions.empty?

      [profile.skeleton, profile.fractions.flat_map { |fraction| [ranks.fetch(fraction), fraction > count ? fraction : -1] }]
    end
  end
end
