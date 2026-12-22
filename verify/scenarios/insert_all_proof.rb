# insert_all 은 created_at/updated_at 을 DB 의 실제 시계(밀리초)로 채운다.
class InsertAllProof < Proven::Proof
  setup do
    User.create!(name: "alice")
  end

  action :import, name: %w[bob carol] do |name:|
    User.insert_all([{ name: name }])
  end

  always "사용자는 세 명을 넘지 않는다" do
    User.count <= 3
  end
end
