# setup이 insert_all로 행을 넣는다: created_at/updated_at을 DB의 실제 시계가 채우므로 setup이 실행할 때마다 다른 상태를 만든다.
# 까닭은 무작위 값도 Ruby의 시각도 아니고 데이터베이스의 시계다.
class InsertAllSetupProof < Proven::Proof
  setup do
    User.insert_all([{ name: "alice" }, { name: "bob" }])
  end

  action :rename, user: User do |user:|
    user.update!(name: "#{user.name}2") if user.name.size < 6
  end

  always "사용자는 두 명이다" do
    User.count == 2
  end
end
