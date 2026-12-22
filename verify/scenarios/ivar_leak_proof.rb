# 블록 밖으로 새어 나가면 안 되는 것: 인자로 받은 값을 고친 것, 저장하지 않은 레코드의 변경.
class IvarLeakProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5); @sym = :s; @all = [@a, [@a.user]] }
  action(:mutate, n: [nil, 1, 1, "s", :s, true], words: [["a"], []]) do |n:, words:|
    assert_includes [["a"], []], words
    assert_equal 5, @a.balance
    @a.balance = 99; words << "b"; words.first << "!"
  end
  action(:pos, a: 1..2, b: %w[p q]) { |a, b| assert_kind_of Integer, a; assert_kind_of String, b }
  action(:kw, if: [1], class: [2]) { |**opts| assert_equal({ if: 1, class: 2 }, opts) }
  always("그대로") { @a.balance == 5 && @sym == :s && @all == [@a, [@a.user]] }
end
