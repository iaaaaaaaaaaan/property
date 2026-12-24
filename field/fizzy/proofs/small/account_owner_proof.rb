require_relative "../fizzy_world"

# 계정의 주인: 계정에는 언제나 살아 있는 주인이 꼭 하나 있다. 아무도 주인을 내보내거나 강등하지 못하고, 관리자가 아닌 사람은 남의 역할을
# 바꾸지 못한다. 모든 행동은 실제 HTTP 요청이고, 무엇이 허용되는지는 앱의 can_administer?를 부르지 않고 여기 따로 적는다.
# 작은 세계: 역할이나 소속이 실제로 바뀌는 일은 두 번까지다. 두 번 바뀐 뒤에 오는 요청도 보내 보고 응답과 결과를 확인하지만, 세 번째로 바뀐 뒤의 상태는
# 보지 않는다. 역할로 적어 보내는 말은 admin과 owner 둘이다(앱은 admin이 아닌 말을 모두 member로 바꾼다).
class AccountOwnerSmallProof < Proven::Proof
  include FizzyWorld

  opaque_tokens
  budget seconds: 900

  PEOPLE = %w[ Olive Adam Mia ].freeze

  setup do
    @changes = 0
    @account, owner = create_account
    adam = create_user(@account, "Adam", role: :admin)
    mia = create_user(@account, "Mia")
    @tokens = [ owner, adam, mia ].to_h { |user| [ user.name, api_token(user) ] }
  end

  # 요청의 role에 "owner"를 적어 보내는 사람도 있다. 앱은 모르는 역할을 member로 바꾼다.
  action :change_role, actor: PEOPLE, target: PEOPLE, role: %w[ admin owner ] do |actor:, target:, role:|
    by, whom = person(actor), person(target)
    before = whom.role
    status = api(:patch, "/users/#{whom.id}/role", token: @tokens[actor], account: @account, params: { user: { role: role } })

    if !by.active? then assert_equal 403, status
    elsif !whom.active? then assert_equal 404, status
    elsif %w[ owner admin ].include?(by.role) && before != "owner" && actor != target
      assert_equal 204, status
      assert_equal (role == "admin" ? "admin" : "member"), person(target).role
      @changes += 1 if person(target).role != before
    else
      assert_equal 403, status
      assert_equal before, person(target).role
    end
  end

  action :remove, actor: PEOPLE, target: PEOPLE do |actor:, target:|
    by, whom = person(actor), person(target)
    status = api(:delete, "/users/#{whom.id}", token: @tokens[actor], account: @account)

    if !by.active? then assert_equal 403, status
    elsif !whom.active? then assert_equal 404, status
    elsif whom.role == "owner"
      assert_equal (actor == target ? 422 : 403), status
      assert person(target).active?
    elsif actor == target || %w[ owner admin ].include?(by.role)
      assert_equal 204, status
      assert_not person(target).active?
      @changes += 1
    else
      assert_equal 403, status
      assert person(target).active?
    end
  end

  bound("바뀌는 일은 두 번까지") { @changes <= 2 }

  always "계정에는 살아 있는 주인이 꼭 하나 있고, 그 사람은 바뀌지 않는다" do
    User.where(role: "owner", active: true).pluck(:name) == [ "Olive" ]
  end

  always "내보낸 사람은 로그인 신원과 이어져 있지 않다" do
    User.where(active: false).where.not(identity_id: nil).none?
  end

  sometimes("Mia가 관리자가 되어 Adam을 내보낸다") { person("Mia").role == "admin" && person("Mia").active? && !person("Adam").active? }

  private
    def person(name)
      User.find_by!(name: name)
    end
end
