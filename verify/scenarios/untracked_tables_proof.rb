# Proven 이 상태로 다루지 않는 표: Rails 가 스키마를 관리하는 표(ar_internal_metadata 등)와 SQLite 의 통계 표.
# 앱이 거기에 쓰면 걸음마다 되돌려지지 않아 다른 상태로 새어 나간다. 판정하지 말아야 하고,
# 실행이 끝난 뒤에는 그 표들도 실행 전 그대로여야 한다.
class UntrackedMetadataProof < Proven::Proof
  setup { User.create!(name: "alice") }
  action(:add) { User.create!(name: "bob") if User.count < 2 }
  action(:maintenance_on) { ActiveRecord::Base.connection_pool.internal_metadata[:maintenance] = "on" }
  always("점검 모드는 켜지지 않는다") { ActiveRecord::Base.connection_pool.internal_metadata[:maintenance] != "on" }
end

class UntrackedStatisticsProof < Proven::Proof
  setup { User.create!(name: "alice") }
  action(:add) { User.create!(name: "bob") if User.count < 2 }
  action(:analyze) { ActiveRecord::Base.connection.execute("ANALYZE") }
  always("사용자는 둘을 넘지 않는다") { User.count <= 2 }
end
