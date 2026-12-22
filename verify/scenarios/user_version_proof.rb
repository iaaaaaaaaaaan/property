# 앱이 PRAGMA user_version 에 값을 적어 둔다(데이터 형식 버전 같은 것).
class UserVersionProof < Proven::Proof
  setup do
    Token.create!(label: "ci", digest: "abc")
  end

  action :bump do
    connection = ActiveRecord::Base.connection
    version = connection.select_value("PRAGMA user_version")
    connection.execute("PRAGMA user_version = #{version + 1}")
  end

  always "user_version 은 1 을 넘지 않는다" do
    ActiveRecord::Base.connection.select_value("PRAGMA user_version") <= 1
  end
end
