# 막는 것 2: 앱이 스스로 가진 프로세스 안의 캐시(FragmentCache::STORE, ActiveSupport::Cache::MemoryStore). 로그인한 사람의 GET 하나면 걸린다.
# 이 앱의 test 환경은 이미 config.cache_store = :null_store다. CAMPFIRE_RESPONSE_CACHE_MB=0으로 실행하면 풀린다.
require_relative "../campfire_world"
class OnePageProof < Proven::Proof
  include CampfireWorld
  setup do
    create_account
    @jz = create_person("jz")
  end
  action(:look) { as(@jz) { get user_profile_path; assert_response :success } }
  always("jz가 있다") { User.exists?(@jz.id) }
end
