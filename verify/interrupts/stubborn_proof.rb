# 걸음 하나가 SQLite 문장 하나 안에서 몇 초를 보낸 다음(읽기만 하는 문장이라 DB를 잠그지 않는다) 행을 쓴다.
# SQLite 문장이 도는 동안 그 프로세스는 신호도, "부모가 사라졌다"는 소식도 처리하지 못한다.
# 주 프로세스가 중단 신호를 받고, 탐색하던 프로세스가 끝나기를 기다리지 않은 채 DB를 되돌리면
# 그 뒤에 쓰인 행이 테스트 DB에 남는다.
class StubbornProof < Proven::Proof
  ROUNDS = 15_000_000

  setup { User.create!(name: "first") }

  action :write_late do
    counted = User.connection.select_value(<<~SQL)
      WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM c WHERE x < #{ROUNDS}) SELECT count(*) FROM c
    SQL
    User.create!(name: "late #{User.count} #{counted}")
  end

  always("이름은 겹치지 않는다") { User.distinct.count(:name) == User.count }
end
