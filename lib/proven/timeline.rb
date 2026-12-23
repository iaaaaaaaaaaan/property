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
  # That holds for the times the clock handed out, and only for those. A time
  # somebody wrote down - in the proof, in the app, in a fixture - is data like any
  # other, and its fraction stays what it is: "10:00:00.000001" and
  # "10:00:00.000002" in a column are two values, and an app may well tell them
  # apart. So a fraction counts by its rank only if the clock gave it out on the
  # way into this state, or if it already counted so in the state before (see
  # Clock#own?); and what stands around the fraction - how many digits were
  # written, which zone - stays in the data as it is.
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

    # [head, microseconds, tail, digits] if +text+ is a time with a fraction of a
    # second, no finer than a microsecond; +digits+ is how many were written after
    # the point. (A time on the whole second is left as it is.)
    def split(text)
      # (Most strings are no times, and some are no text at all: bytes that are not
      # valid in their encoding cannot be matched, and cannot be a time either.)
      return nil unless text.bytesize.between?(SHORTEST, LONGEST) && text.ascii_only?

      match = TEXT.match(text) or return nil
      fraction = match[2].ljust(6, "0").to_i
      fraction.zero? ? nil : [match[1], fraction, match[4], match[2].size + match[3].size]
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

          head, fraction, tail, digits = split(cell)
          next unless head

          bare ||= rows.map(&:dup)
          # (no cell is an array, so this cannot be taken for a value of the app's)
          bare[index][position] = [head, tail, digits]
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
        head, fraction, tail, digits = split(value)
        return value unless head

        fractions << fraction
        [MARK, head, tail, digits]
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

    # The second (since 1970) around which a bare number counts as a time (see
    # timeless); nil, and none does. Set by a process that compares without times.
    class << self
      attr_accessor :around
    end

    # How far from +around+ such a number may lie: 400 days.
    HORIZON = 400 * 86_400
    # A run of digits that may be a time counted since 1970 in seconds,
    # milliseconds, microseconds or nanoseconds (with what follows a point).
    EPOCH = /(?<![\d.])\d{10}(?:\d{3}){0,3}(?:\.\d+)?(?![\d.])/

    def epochal?(number)
      return false unless around && number.finite?

      [1, 1_000, 1_000_000, 1_000_000_000].any? { |scale| (number / scale - around).abs <= HORIZON }
    end

    # A time written as one run of digits, year first - what strftime("%Y%m%d%H%M%S")
    # gives, the way receipts and versions are numbered - with or without the
    # digits of a fraction.
    STAMP = /(?<![\d.])\d{14}(?:\d{3}){0,3}(?![\d.])/

    def stamp?(digits)
      return false unless around

      year, *rest = [digits[0, 4], digits[4, 2], digits[6, 2], digits[8, 2], digits[10, 2], digits[12, 2]].map(&:to_i)
      month, day, hour, minute, second = rest
      return false unless month.between?(1, 12) && day.between?(1, 31) && hour < 24 && minute < 60 && second < 60

      (Time.utc(year, month, day, hour, minute, second).to_i - around).abs <= HORIZON
    end

    # A time as text, wherever it stands in a string, with or without a fraction.
    ANY = /\d{4}-\d\d-\d\d[ T]\d\d:\d\d:\d\d(?:\.\d+)?(?:Z| ?UTC| ?[+-]\d\d:?\d\d)?/

    # +value+ (plain data: a row, the data of a job, the proof's variables) with
    # every time taken out of it altogether - not cut down to its second, as in a
    # profile, but gone. What is left is what does not change when the same things
    # happen at other times.
    #
    # A time may also be kept as a bare number - the seconds since 1970
    # (Time.current.to_i), or the milliseconds - and nothing about a number says
    # so. Where +around+ is set, a number that lies within HORIZON of that second
    # counts as a time, and so does such a run of digits in a string; and so does
    # a run of digits that spells a time within HORIZON, year first (see STAMP).
    def timeless(value)
      case value
      when String
        return value unless value.valid_encoding?

        bare = value.match?(ANY) ? value.gsub(ANY, MARK) : value
        return bare unless around

        bare = bare.gsub(EPOCH) { |digits| epochal?(digits.to_r) ? MARK : digits } if bare.match?(EPOCH)
        bare.match?(STAMP) ? bare.gsub(STAMP) { |digits| stamp?(digits) ? MARK : digits } : bare
      when Integer then epochal?(value) || (value.positive? && STAMP.match?(value.to_s) && stamp?(value.to_s)) ? MARK : value
      when Float, Rational then epochal?(value) ? MARK : value
      # (What a cookie says may hold a time as it is, where the app has Rails
      # write its cookies with Marshal.)
      when Time, DateTime then MARK
      when Array then value.map { |item| timeless(item) }
      when Hash
        if value.size == 2 && value["time"].is_a?(Integer) && (value.key?("zone") || value.key?("offset"))
          MARK
        else
          value.to_h { |key, item| [timeless(key), timeless(item)] }
        end
      else value
      end
    end

    # { microseconds => rank } over the fractions of all +profiles+.
    def ranks(profiles)
      profiles.flat_map(&:fractions).uniq.sort.each_with_index.to_h
    end

    # { microseconds => what it counts as } for a state whose fractions rank as
    # +ranks+: its rank alone if the fraction is one of the clock's (the block says
    # so), its rank and the fraction itself if somebody wrote it down.
    def marks(ranks)
      ranks.to_h { |fraction, rank| [fraction, [rank, yield(fraction) ? -1 : fraction].freeze] }
    end

    # What +profile+ comes to in a state whose fractions count as +marks+. Two
    # pieces of data from two states with the same key cannot be told apart by
    # anything that only asks, of the times the clock gave out, which second a
    # time lies in and which of two times is the earlier.
    def key(profile, marks)
      return profile.skeleton if profile.fractions.empty?

      [profile.skeleton, profile.fractions.flat_map { |fraction| marks.fetch(fraction) }]
    end

    # A message Rails has signed (generate_token_for, signed_id, a signed global
    # id): its payload in Base64, two dashes, the signature. With expires_in the
    # payload carries the time the message runs out at, to the millisecond.
    SIGNED = %r{[A-Za-z0-9+/_-]{4,}={0,2}--\h{40,}}

    # A run of hexadecimal digits long enough to be a digest or a version stamp -
    # what an ETag, a cache key or a fingerprint is made of - or a signed message.
    DIGEST = Regexp.union(SIGNED, /\h{16,}/)

    # Are +theirs+ and +ours+ - two values stripped of their fractions (see strip)
    # - the same but for digests in their strings that stand in for one another?
    # A digest made from a time (the ETag of a record is one: Rails makes it from
    # updated_at, microseconds and all) is another digest when the clock keeps
    # another pace, and says nothing but "this version, not that one". So is a
    # signed message that runs out (a password reset link): what the app does
    # with it - take it, turn it down - still has to come out as it did.
    #
    # +pairs+ - [{ theirs => ours }, { ours => theirs }] - keeps which digest
    # stands for which from one comparison to the next: each must keep the partner
    # it had, as an order-preserving renaming of times keeps equal times equal.
    # (Every digest is entered, also where the two values are the same.)
    def alike?(theirs, ours, pairs)
      if theirs.instance_of?(String) && ours.instance_of?(String)
        return Values.exact(theirs) == Values.exact(ours) unless theirs.encoding == ours.encoding && theirs.valid_encoding? && ours.valid_encoding?

        once = theirs.scan(DIGEST)
        again = ours.scan(DIGEST)
        blank = ->(run) { "\u0000" * run.size }
        once.size == again.size && theirs.gsub(DIGEST, &blank) == ours.gsub(DIGEST, &blank) &&
          once.zip(again).all? { |one, other| (pairs[0][one] ||= other) == other && (pairs[1][other] ||= one) == one }
      elsif theirs.instance_of?(Array) && ours.instance_of?(Array)
        theirs.size == ours.size && theirs.each_index.all? { |index| alike?(theirs[index], ours[index], pairs) }
      elsif theirs.instance_of?(Hash) && ours.instance_of?(Hash)
        theirs.size == ours.size && Values.exact(theirs.keys) == Values.exact(ours.keys) &&
          theirs.values.zip(ours.values).all? { |one, other| alike?(one, other, pairs) }
      else
        Values.exact(theirs) == Values.exact(ours)
      end
    end
  end
end
