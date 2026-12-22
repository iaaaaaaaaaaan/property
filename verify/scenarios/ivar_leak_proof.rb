class IvarLeakProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5); @tags = ["x"]; @sym = :s; @all = [@a, [@a.user]] }
  action(:mutate, n: [nil, 1, 1, "s", :s, true], words: [["a"], []]) do |n:, words:|
    assert_equal ["x"], @tags
    assert_equal 5, @a.balance
    @tags << "y"; @tags.first << "z"; @a.balance = 99; words << "b"; words.first << "!"
    @new = 1
  end
  action(:pos, a: 1..2, b: %w[p q]) { |a, b| assert_kind_of Integer, a; assert_kind_of String, b }
  action(:kw, if: [1], class: [2]) { |**opts| assert_equal({ if: 1, class: 2 }, opts) }
  always("그대로") { @tags == ["x"] && @new.nil? && @a.balance == 5 && @sym == :s && @all == [@a, [@a.user]] }
end
