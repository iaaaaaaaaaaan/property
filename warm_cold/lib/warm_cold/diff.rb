module WarmCold
  module Diff
    module_function

    # Hides what changes on every render: nonces, CSRF tokens, signed values.
    def tidy(body)
      text = body.to_s.dup.force_encoding("UTF-8").scrub
      text = pretty(text) if text.start_with?("{", "[")
      text.gsub(/(nonce|authenticity_token" value|csrf-token" content|csp-nonce" content)="[^"]*"/, '\1=""').gsub(%r{[\w+/=%-]{60,}}, "TOKEN")
    end

    # Pairs of [ warm, cold ] excerpts around the first difference of each line.
    def between(warm, cold)
      return [] if warm == cold
      a, b = [ warm, cold ].map { |text| text.lines.map(&:strip).reject(&:empty?) }
      only_a, only_b = without(a, b), without(b, a)
      if only_a.empty? && only_b.empty? # the same lines in another order
        index = a.zip(b).index { |x, y| x != y } || b.size
        only_a, only_b = [ a[index].to_s ], [ b[index].to_s ]
      end
      [ only_a.size, only_b.size ].max.times.first(200).map { |i| excerpt(only_a[i].to_s, only_b[i].to_s) }.reject { |x, y| x == y }
    end

    # Like Array#-, but a line that is there twice has to go twice.
    def without(lines, others)
      left = others.tally
      lines.reject { |line| left[line]&.positive? && left[line] -= 1 }
    end

    def shape(pair) = pair.map { |text| text.gsub(/\h{8,}|\d+/, "#") }

    def excerpt(a, b)
      index = a.chars.zip(b.chars).index { |x, y| x != y } || [ a.size, b.size ].min
      from = [ index - 60, 0 ].max
      [ a[from, 170].to_s, b[from, 170].to_s ]
    end

    def pretty(text)
      JSON.pretty_generate(JSON.parse(text))
    rescue JSON::ParserError
      text
    end
  end
end
