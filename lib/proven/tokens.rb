# frozen_string_literal: true

module Proven
  # The random bytes an app is given to make something of that is unlike anything
  # else: a token (SecureRandom.hex, uuid, base58, has_secure_token), the salt of
  # a password digest, the IV of an encrypted value. They come from two places -
  # Random.urandom, which SecureRandom asks, and OpenSSL::Random.random_bytes.
  #
  # Which bytes they are differs from run to run, so a world that keeps something
  # made of them is another world every time it is run, and no step ever ends the
  # same way twice. A proof that says opaque_tokens takes such a value for what it
  # is meant to be: a new value each time, unlike every other, and nothing more.
  # Then the search keeps the bytes each step was given, with the step, and a
  # step that is taken once more from the same state is given the same bytes
  # (see Runtime#perform): the world is the same world every time.
  #
  # That the app makes nothing of which bytes they are is the proof's assumption,
  # and it is put to the test: the whole world is gone through again, several
  # times, with bytes drawn anew, and everything but the values made of them has
  # to come out the same (see Explorer#audit_tokens, #unlike). What is found is
  # still run from scratch with bytes nobody chose, like everything that is
  # reported as found.
  #
  # Whether what differs between two runs is such a value is told from the
  # values (see #unlike, #values): in text, each stretch that differs has to be
  # a value by itself - written the way tokens are written, and telling enough
  # by the bytes of it that differ from run to run, not by what stands around
  # them or between them.
  #
  # And it is told from the bytes that went into it. What a value can tell is
  # at most what it was made of: the digest of a four-letter code is as long as
  # the digest of a token and is one of 65,536. The bytes are handed out here,
  # so it is known in what portions the app asked for them (see #asks), and a
  # step that asked for a portion too small to be unlike every other is taken
  # again with that portion alone drawn anew, to see what hangs on it (see
  # Explorer#audit_asks).
  #
  # The doors are Chance's; here is what they are told to hand out.
  module Tokens
    # A value made of random bytes passes for one that is unlike any other only
    # if the part of it that differs from one run to the next can tell at least
    # this many bits: two six-digit codes meet often enough.
    LEAST = 48
    # How much one byte of such a part can tell at most, by what the part is made
    # of: digits; hex digits; letters of one case, with or without digits; the
    # alphabets tokens are usually written in (base58, base64, a UUID's dashes,
    # what bcrypt writes); any byte at all.
    ALPHABETS = [
      [/\A[0-9]+\z/, 3.3], [/\A(?:[0-9a-f]+|[0-9A-F]+)\z/, 4], [/\A(?:[0-9a-z]+|[0-9A-Z]+)\z/, 5],
      [%r{\A[0-9A-Za-z+/=_.$-]+\z}, 6], [//, 8]
    ].freeze
    # The bytes each of these alphabets is written with, by their number - and
    # those tokens are written with in text at all (LETTERS: the widest's).
    WRITTEN = ALPHABETS.first(4).to_h { |alphabet, _| [alphabet, Array.new(256) { |byte| alphabet.match?(byte.chr) }.freeze] }.freeze
    LETTERS = WRITTEN.fetch(ALPHABETS[3].first)
    # Those of them that hold the parts of a value together rather than tell
    # something: the dashes of a UUID, the dollar signs of a password digest, the
    # slashes of a path. (Where the two runs have another one each, it tells.)
    JOINTS = Array.new(256) { |byte| "+/=_.$-".include?(byte.chr) }.freeze
    # What Rails writes an encrypted attribute as (Active Record Encryption): the
    # payload, the IV it was sealed with and the tag that vouches for both.
    SEALED = %r{\A\{"p":"[A-Za-z0-9+/=]*","h":\{"iv":"[A-Za-z0-9+/=]+","at":"[A-Za-z0-9+/=]+"}
    # Ruby's own library on the way from whoever wants a token to the door.
    LIBRARY = %r{/random/formatter\.rb\z|/securerandom\.rb\z|\A<internal:}
    # This gem's own files (the doors on that way).
    OWN = "#{File.dirname(__FILE__)}/"
    # How many places up the way are told, at most.
    PLACES = 3
    # How many of the values that stood for one value of the search in other
    # runs are kept, to tell which of its bytes differ at all (see telling).
    KEPT = 8
    # What one byte of text can tell at most (the widest alphabet text is
    # written in).
    LETTER = 6
    # What is found of a value that other bytes may clear (see values): it is
    # then run again with other bytes by whoever can (Explorer#in_reverse).
    OTHER_BYTES = %i[edge narrow].freeze
    NOTHING = [].freeze
    private_constant :NOTHING

    class << self
      # Is a block running whose bytes are kept?
      def on?
        !@taken.nil?
      end

      # From here on the bytes that are asked for are kept. +script+: the bytes to
      # hand out - [[who asked, bytes], ...], as #finish returned them when the
      # same block was run before - or nil: then every one is drawn.
      def begin(script)
        @script = script&.each_with_object({}) do |(place, bytes, choosing), waiting|
          (waiting[[place, choosing && choosing[2]]] ||= []) << bytes
        end
        @taken = []
        @chosen = 0
        @choosing = @marked = nil
        @places = Hash.new(0)
      end

      # Stops keeping. Returns what was handed out: [[who asked, bytes, for which
      # choosing of letters], ...] (see choosing; nil for bytes that were asked
      # for as bytes).
      def finish
        taken = @taken
        @script = @taken = @choosing = @marked = @places = nil
        (taken || []).freeze
      end

      # (called by the door at Random::Formatter#choose) A library is choosing
      # +count+ letters out of +letters+ for one token - SecureRandom.alphanumeric,
      # and Rails' base58 and base36 by way of it - and draws a number for every
      # few of them. Those numbers are one asking, and it can tell what so many
      # letters out of so many can.
      #
      # It is kept as [which choosing of the block, how many bits, which choosing
      # at its place in the code]. The last is what its numbers are given again
      # by: a number that is drawn anew may be one the library cannot use, and
      # the one it then draws in its stead must not be the next choosing's.
      def choosing(letters, count)
        before = [@choosing, @marked]
        if letters.respond_to?(:size) && letters.size > 1 && count.is_a?(::Integer) && count.positive?
          @choosing = [@chosen += 1, count * Math.log2(letters.size)].freeze
          @marked = nil
        end
        yield
      ensure
        @choosing, @marked = before
      end

      # What a block asked for, going by what it was handed (+script+, as finish
      # returned it): [[where in the script its bytes are, how many bits it can
      # tell at most, who asked], ...]. Bytes that were asked for as bytes are an
      # asking each (SecureRandom.hex(2): sixteen bits); the numbers drawn for one
      # choosing of letters are one.
      def asks(script)
        found = []
        (script || NOTHING).each_with_index do |(place, bytes, choosing), index|
          if choosing && found.last && found.last[3] == choosing.first
            found.last[0] << index
          else
            found << [[index], choosing ? choosing[1] : bytes.bytesize * 8, place, choosing&.first]
          end
        end
        found.map { |asked| asked.first(3) }
      end

      # Were two runs of a block handed the same bytes but for those of one
      # asking? +given+, +drawn+: what each was handed (as finish returned it);
      # +asked+: an asking of the first (see asks).
      def same_but?(given, drawn, asked)
        place, _, choosing = given[asked.first.first]
        if choosing
          others = ->(script) { script.reject { |at, _, chosen| chosen && at == place && chosen[2] == choosing[2] } }
          others.call(given) == others.call(drawn)
        else
          given.size == drawn.size && given.each_index.all? { |index| asked.first.include?(index) || given[index] == drawn[index] }
        end
      end

      # (called by a door) What a call for +size+ random bytes is answered with:
      # the bytes the script has for whoever asks - the next ones it has for that
      # very place in the code, so that bytes somebody else asks for on the way
      # (a process that has just begun draws some for itself) take nothing from
      # it - or, where it has none, what the block draws. (Where the script has
      # nil in the place of bytes, those are to be drawn anew: the ones after
      # them at that place stay whose they were.)
      def draw(size)
        place = whereabouts
        choosing = @choosing && (@marked ||= [*@choosing, @places[place] += 1].freeze)
        ready = @script && @script[[place, choosing && choosing[2]]]
        if ready && !ready.empty?
          if ready.first.nil?
            ready.shift
          elsif ready.first.bytesize == size
            bytes = ready.shift
            @taken << [place, bytes, choosing]
            return bytes.dup
          end
        end
        drawn = yield
        @taken << [place, drawn.dup.freeze, choosing] if drawn.instance_of?(::String)
        drawn
      end

      # Where +theirs+ and +ours+ - two pieces of data, each from one run - are not
      # the same but for values made of random bytes: [why, where, theirs, ours],
      # or nil if they are the same but for those.
      #
      # Two strings that differ pass if what differs of them (see values) are
      # values as long in both, each of which can tell enough (LEAST) and stands
      # for the same partner wherever it turns up: +pairs+ - [{ theirs => ours },
      # { ours => theirs }] - keeps that from one comparison to the next, as a
      # renaming keeps equal values equal and different ones different. Nothing
      # else may differ. +why+ is :short (a value that cannot tell enough to be
      # unlike every other), :edge (one that cannot by the bytes of it that
      # differ here, and could if some of the others only happen to be alike:
      # other bytes will tell), :narrow (one that could if its letters only
      # happen to be all digits), :plain (text that differs and is not written
      # the way such values are), :paired (a value that stood for another one
      # before) or :other.
      #
      # (+pairs+ also keeps, under keys of its own, what the values were in other
      # runs and which were weighed already - see telling, value_at.)
      #
      # An object that is neither of these is looked into if it is a plain one -
      # all it is, is its class and what its instance variables hold - and the
      # other is one of the same class with the same variables: an app may hand
      # its jobs the GlobalID of a record whose id is drawn at random.
      #
      # +passed+, if given, is told every pair of strings that was let pass:
      # [where, theirs, ours].
      def unlike(theirs, ours, pairs, path = [], passed = nil)
        if theirs.instance_of?(::String) && ours.instance_of?(::String)
          return nil if theirs == ours && theirs.encoding == ours.encoding
          return [:other, path.dup, theirs, ours] unless theirs.encoding == ours.encoding && theirs.bytesize == ours.bytesize

          found = values(theirs, ours, pairs)
          return [found, path.dup, theirs, ours] if found.is_a?(::Symbol)

          found.each do |one, other|
            return [:paired, path.dup, theirs, ours] unless (pairs[0][one] ||= other) == other && (pairs[1][other] ||= one) == one
          end
          passed&.push([path.dup, theirs, ours])
          nil
        elsif theirs.instance_of?(::Array) && ours.instance_of?(::Array)
          return [:other, path.dup, theirs, ours] unless theirs.size == ours.size

          theirs.each_index do |index|
            path << index
            trouble = unlike(theirs[index], ours[index], pairs, path, passed)
            path.pop
            return trouble if trouble
          end
          nil
        elsif theirs.instance_of?(::Hash) && ours.instance_of?(::Hash)
          return [:other, path.dup, theirs, ours] unless Values.exact(theirs.keys) == Values.exact(ours.keys)

          theirs.each_key do |key|
            path << key
            trouble = unlike(theirs[key], ours[key], pairs, path, passed)
            path.pop
            return trouble if trouble
          end
          nil
        else
          same =
            begin
              Values.exact(theirs) == Values.exact(ours)
            rescue ::TypeError, ::ArgumentError
              false # (what cannot be written down cannot be told to be the same)
            end
          return nil if same

          names = made_of(theirs)
          return [:other, path.dup, theirs, ours] unless names && theirs.class == ours.class && names == made_of(ours)

          names.each do |name|
            path << name
            trouble = unlike(theirs.instance_variable_get(name), ours.instance_variable_get(name), pairs, path, passed)
            path.pop
            return trouble if trouble
          end
          nil
        end
      end

      # How many values +pairs+ has a partner for. (A value in a text is told by
      # two things, see values: it is counted once.)
      def count(pairs)
        pairs.first.count { |told, _| told.instance_of?(::String) }
      end

      # May +ours+ be what was drawn where +theirs+ was drawn in another run -
      # the same but for values made of random bytes, as far as these two alone
      # can tell? (Two values that happen to have some bytes alike seem shorter
      # than they are, see values: where a step of one run is to be taken in
      # another, that is no reason to give it the other run's value.)
      def anew?(theirs, ours)
        trouble = unlike(theirs, ours, [{}, {}])
        trouble.nil? || trouble.first == :edge
      end

      # The same for two lists whose order means nothing (the jobs that wait):
      # each of +theirs+ must have one of +ours+ that is the same but for such
      # values, and none may be left over. (The one at the same place is tried
      # first: two runs of the same steps put their jobs on the queue in the same
      # order.)
      def unlike_in_any_order(theirs, ours, pairs)
        return [:other, [], theirs.size, ours.size] unless theirs.size == ours.size

        left = ours.each_with_index.to_a
        theirs.each_with_index do |one, place|
          edge = false
          found = left.each_index.sort_by { |index| left[index].last == place ? 0 : 1 }.find do |index|
            tried = [pairs[0].dup, pairs[1].dup]
            if (trouble = unlike(one, left[index].first, tried))
              edge ||= OTHER_BYTES.include?(trouble.first) && left[index].last == place
              next false
            end

            pairs[0].replace(tried[0])
            pairs[1].replace(tried[1])
            true
          end
          return [edge ? :edge : :other, [], one, nil] unless found

          left.delete_at(found)
        end
        nil
      end

      # The values made of random bytes that two strings of one length differ in,
      # each as what it is told by wherever it turns up: [[theirs, ours], ...] -
      # or why what differs of them is no such value (:short, :edge, :narrow,
      # :plain).
      #
      # In text, such a value is written in an alphabet (see ALPHABETS), and it
      # ends where something stands that no token is written with and that both
      # strings have alike - a quote, a comma, a space. What differs is looked at
      # stretch by stretch between those: two short codes side by side are two
      # short codes, not one long value. A stretch in which something differs
      # that is not written in such an alphabet is no value made of random bytes:
      # a piece of ordinary text is another one.
      #
      # What a value can tell is what the bytes of it tell that differ from run
      # to run (see telling): the text it stands in adds nothing, be it a path
      # before a short code, a word the code is glued to, or the day that stands
      # between two halves of it. Two values of which some bytes happen to be
      # alike then seem shorter than they are. Where that alone makes one too
      # short, it is :edge and not :short, for whoever can draw other bytes to do
      # so and see: what the value was in each of those runs is kept (in
      # +pairs+), and a byte counts that differed in any of them. :narrow is the
      # same for a value whose letters happen to be all digits, or all of one
      # case, and that could tell enough in a wider alphabet.
      #
      # It is told by two things, and each of them must stand for the same thing
      # wherever it turns up. One is what differs with as much put back of what
      # the two begin and end with alike as is written in the same alphabet: two
      # tokens that happen to begin with the same letter are then still taken
      # whole, whichever other value they are held against. The other - [:part,
      # ...] - is the same, but put back only as far as letters and digits go:
      # the token at the end of an address is then the token that stands in its
      # own column, and an address that leads to another record's is found out.
      #
      # A value that told enough once is known from then on by what differed of
      # it and of its partner ([:core, ...], from the first byte that differs to
      # the last): wherever the two turn up again in that run, in whatever text,
      # they are not weighed again.
      #
      # An encrypted attribute as Rails writes it (SEALED) is one value: nothing
      # is made of its parts but by whoever has the key.
      #
      # Of bytes that are not text (a UUID kept as sixteen bytes) it is the whole
      # value that stands for its partner. There is nothing in them to say where
      # a value made of random bytes begins and ends: what differs of two of them
      # begins a byte later whenever their first random bytes happen to be the
      # same, and a part that is cut differently from one comparison to the next
      # is not recognized as the value that had a partner already.
      def values(theirs, ours, pairs = nil)
        one = theirs.b
        other = ours.b
        unless text?(theirs) && text?(ours)
          return [[one, other]] if known?(pairs, one, other) || telling([one, other], pairs) >= LEAST

          return weight(one, other) >= LEAST ? :edge : :short
        end

        size = one.bytesize
        head = 0
        head += 1 while head < size && one.getbyte(head) == other.getbyte(head)
        tail = size
        tail -= 1 while tail > head && one.getbyte(tail - 1) == other.getbyte(tail - 1)
        sealed = SEALED.match?(theirs) && SEALED.match?(ours)
        found = []
        first = last = nil
        (head..tail).each do |index|
          if index < tail
            byte = one.getbyte(index)
            if byte != other.getbyte(index)
              first ||= index
              last = index
              next
            end
            next if LETTERS[byte]
          end
          next unless first

          value = value_at(one, other, first, last, pairs, sealed)
          return value if value.is_a?(::Symbol)

          found.concat(value)
          first = nil
        end
        return found unless sealed

        known?(pairs, one, other) || telling([one, other], pairs) >= LEAST ? [[one, other]] : :short
      end

      # How many bits each of two runs of bytes of one length could tell, at most,
      # if every byte of them told something - going by the alphabet the two are
      # written in (by both: a token of hex digits now and then has no letter in
      # it), piece by piece between the joints the two have alike, which tell
      # nothing: two six-digit codes with a dash between them are twelve digits.
      # (What they do tell is what telling says: this is what they could.)
      def weight(one, other = one)
        bits = 0
        from = 0
        size = one.bytesize
        (0..size).each do |index|
          next unless index == size || (JOINTS[one.getbyte(index)] && one.getbyte(index) == other.getbyte(index))

          bits += (index - from) * alphabet_of(one.byteslice(from, index - from) + other.byteslice(from, index - from)).last if index > from
          from = index + 1
        end
        bits.floor
      end

      # What +pairs+ keeps of the values other runs had (see telling), by itself:
      # whoever goes through the world again may begin with it.
      def seen(pairs)
        pairs.first.select { |key, _| key.instance_of?(::Array) && key.first == :seen }
      end

      # Where +ours+ is not what +theirs+ is - two pieces of data of one shape, as
      # two runs of one step left them: [[where, from, upto], ...]. Of a text of
      # the same length it is told place by place: each run of bytes that tokens
      # are written with (in +theirs+) in which the two differ, from its first
      # byte to its last. Of anything else that differs, the whole of it (from
      # and upto are nil).
      def regions(theirs, ours, path = [], found = [])
        if theirs.instance_of?(::String) && ours.instance_of?(::String)
          return found if theirs == ours && theirs.encoding == ours.encoding

          placed = theirs.encoding == ours.encoding && theirs.bytesize == ours.bytesize && text?(theirs) && text?(ours) &&
            !(SEALED.match?(theirs) && SEALED.match?(ours))
          return found << [path.dup, nil, nil] unless placed

          one = theirs.b
          other = ours.b
          size = one.bytesize
          index = 0
          while index < size
            if one.getbyte(index) == other.getbyte(index)
              index += 1
              next
            end

            from = index
            from -= 1 while from.positive? && LETTERS[one.getbyte(from - 1)]
            upto = index
            upto += 1 while upto < size - 1 && LETTERS[one.getbyte(upto + 1)]
            found << [path.dup, from, upto]
            index = upto + 1
          end
        elsif theirs.instance_of?(::Array) && ours.instance_of?(::Array) && theirs.size == ours.size
          theirs.each_index do |index|
            path << index
            regions(theirs[index], ours[index], path, found)
            path.pop
          end
        elsif theirs.instance_of?(::Hash) && ours.instance_of?(::Hash) && same?(theirs.keys, ours.keys)
          theirs.each_key do |key|
            path << key
            regions(theirs[key], ours[key], path, found)
            path.pop
          end
        elsif !same?(theirs, ours)
          names = made_of(theirs)
          if names && theirs.class == ours.class && names == made_of(ours)
            names.each do |name|
              path << name
              regions(theirs.instance_variable_get(name), ours.instance_variable_get(name), path, found)
              path.pop
            end
          else
            found << [path.dup, nil, nil]
          end
        end
        found
      end

      # Is +ours+ what +theirs+ is at the place +region+ tells of (see regions)?
      def same_at?(theirs, ours, region)
        path, from, upto = region
        one = dig(theirs, path)
        other = dig(ours, path)
        return same?(one, other) unless from && one.instance_of?(::String)

        other.instance_of?(::String) && other.bytesize == one.bytesize && other.b.byteslice(from..upto) == one.b.byteslice(from..upto)
      end

      # What stands in +value+ at +path+ (as regions tells it), or MISSING.
      def dig(value, path)
        path.each do |step|
          value =
            if value.instance_of?(::Array) then step.is_a?(::Integer) && step < value.size ? value[step] : MISSING
            elsif value.instance_of?(::Hash) then value.fetch(step, MISSING)
            elsif step.is_a?(::Symbol) && step.start_with?("@") && value.instance_variable_defined?(step) then value.instance_variable_get(step)
            else MISSING
            end
          return MISSING if value.equal?(MISSING)
        end
        value
      end

      MISSING = Object.new.freeze

      private
        def alphabet_of(part)
          ALPHABETS.find { |alphabet, _| alphabet.match?(part) }
        end

        # Is +string+ text (and not just any bytes)?
        def text?(string)
          string.encoding != ::Encoding::BINARY && string.valid_encoding?
        end

        # Are the two the same, as they are written down?
        def same?(one, other)
          Values.exact(one) == Values.exact(other)
        rescue ::TypeError, ::ArgumentError
          false # (what cannot be written down cannot be told to be the same)
        end

        # Did +one+ stand for +other+ before, going by +pairs+?
        def known?(pairs, one, other)
          !pairs.nil? && pairs[0][one] == other && pairs[1][other] == one
        end

        # How many bits a value can tell by the bytes of it that differ from run to
        # run: +pair+ is the value as the search had it and as it stands now. With
        # +pairs+, what stood for it in other runs is kept there ([:seen, the
        # search's value] => those, up to KEPT of them) and counts as well: a byte
        # that two runs have alike is one the value always has - the day in the
        # middle of a code - or one that happened to come out the same, and only
        # more runs tell which.
        #
        # A byte that differs tells what a letter of its alphabet can - the
        # alphabet of the bytes that differ, in all those runs, piece by piece
        # between the joints they all have alike. (No more than LEAST is told.)
        def telling(pair, pairs)
          texts = pair
          if pairs
            name = [:seen, pair.first]
            seen = pairs[0][name] || NOTHING
            unless seen.include?(pair.last) || seen.size >= KEPT
              seen = (seen + [pair.last]).freeze
              pairs[0][name] = seen
            end
            texts = [pair.first, *seen]
            texts << pair.last unless seen.include?(pair.last)
          end
          one = texts.first
          size = one.bytesize
          bits = 0
          from = 0
          (0..size).each do |index|
            if index < size
              byte = one.getbyte(index)
              next unless JOINTS[byte] && texts.all? { |text| text.getbyte(index) == byte }
            end
            differing = (from...index).select do |at|
              mine = one.getbyte(at)
              texts.any? { |text| text.getbyte(at) != mine }
            end
            unless differing.empty?
              letters = differing.flat_map { |at| texts.map { |text| text.getbyte(at) } }.pack("C*")
              bits += differing.size * alphabet_of(letters).last
              return LEAST if bits >= LEAST
            end
            from = index + 1
          end
          bits.floor
        end

        # What the two could tell if every letter of them told what a letter of
        # text can at most.
        def could_tell(one, other)
          LETTER * one.each_byte.with_index.count { |byte, index| !(JOINTS[byte] && other.getbyte(index) == byte) }
        end

        # The value +one+ and +other+ - two texts, as bytes - differ in from byte
        # +first+ to byte +last+, where everything around it up to the next thing
        # no token is written with is alike: what it is told by (see values), or
        # why it is none. +whole+: the text is one value as a whole, and all that
        # is asked here is whether this stretch is written as such values are.
        def value_at(one, other, first, last, pairs, whole)
          core = [one.byteslice(first, last - first + 1), other.byteslice(first, last - first + 1)]
          written = WRITTEN[alphabet_of(core.join).first] or return :plain
          return NOTHING if whole

          grown = lambda do |joints|
            from = first
            from -= 1 while from.positive? && written[one.getbyte(from - 1)] && (joints || !JOINTS[one.getbyte(from - 1)])
            upto = last
            upto += 1 while upto < one.bytesize - 1 && written[one.getbyte(upto + 1)] && (joints || !JOINTS[one.getbyte(upto + 1)])
            [one.byteslice(from, upto - from + 1), other.byteslice(from, upto - from + 1)]
          end
          part = grown.call(false)
          marked = core.map { |text| [:core, text] }
          unless known?(pairs, *marked)
            if telling(part, pairs) < LEAST
              return :edge if weight(*part) >= LEAST

              return could_tell(*part) >= LEAST ? :narrow : :short
            end
          end
          [grown.call(true), part.map { |text| [:part, text] }, marked]
        end

        # The names of the instance variables of +value+, if it is a plain object:
        # one that is written down (by Marshal) as its class and those variables,
        # and nothing else. A string, a list or a struct with variables of its own,
        # an object that writes itself down its own way, one that cannot be
        # written down: none of these is.
        PLAIN = "o".ord
        private_constant :PLAIN

        def made_of(value)
          return nil if value.nil? || value == true || value == false || value.is_a?(::Numeric) || value.is_a?(::Symbol) || value.is_a?(::Module)

          Marshal.dump(value).getbyte(2) == PLAIN ? value.instance_variables : nil
        rescue ::TypeError, ::ArgumentError
          nil
        end

        # Who is asking for bytes: the first few places up the way that are not
        # Ruby's own library around a generator, nor a door that stands in it.
        def whereabouts
          frames = caller_locations(3, 24)
          frames.reject! do |frame|
            path = frame.path.to_s
            LIBRARY.match?(path) || path.start_with?(OWN)
          end
          frames.first(PLACES).map { |frame| "#{frame.path}:#{frame.lineno}" }.join(" < ").freeze
        end
    end
  end
end
