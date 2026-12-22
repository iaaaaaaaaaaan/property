require "test_helper"

class PropertyTest < ActionDispatch::IntegrationTest
  test "어떤 행동 순서로도 속성이 깨지지 않는다" do
    report = Property.explore(depth: Integer(ENV.fetch("DEPTH", 2)))
    puts report
    assert report.ok?, "속성 위반이 있습니다. test/counterexamples 의 반례 테스트를 보세요."
  end
end
