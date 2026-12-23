# relation_ivar_proof.rb가 알려 준 두 길: 지금 있는 행들은 .to_a로 담고, 쓸 때마다 읽을 질의는 메서드로 정의한다.
class RelationRemedyProof < Proven::Proof
  setup do
    User.create!(name: "root", admin: true)
    @first_admins = User.where(admin: true).to_a
  end

  def admins = User.where(admin: true)

  action :hire, name: %w[ann bob] do |name:|
    User.create!(name: name, admin: true) unless User.exists?(name: name)
  end

  always "처음의 관리자는 계속 관리자다" do
    (@first_admins - admins.to_a).empty?
  end

  sometimes "관리자가 셋이 된다" do
    admins.count == 3
  end
end
