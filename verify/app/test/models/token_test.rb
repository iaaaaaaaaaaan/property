require "test_helper"

class TokenTest < ActiveSupport::TestCase
  test "authenticates by digest" do
    token = Token.create!(label: "ci", digest: "abc")

    assert_equal token, Token.authenticate("abc")
    assert_nil Token.authenticate("xyz")
  end
end
