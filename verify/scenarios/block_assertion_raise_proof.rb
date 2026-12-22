# Rails 의 블록 단언(assert_difference 등)은 블록이 예외를 내면 테스트 로그에 귀띔을 남기려 한다.
# 증명에는 테스트 로그가 없다. 그렇다고 진짜 예외(RecordInvalid) 대신 엉뚱한 NameError 를 보여 주면 안 된다.
class BlockAssertionRaiseProof < Proven::Proof
  setup { User.create!(name: "alice") }

  action :add, name: ["bob", ""] do |name:|
    assert_difference -> { User.count }, 1 do
      User.create!(name: name)
    end
  end

  always("이름 없는 사용자는 없다") { User.where(name: "").none? }
end
