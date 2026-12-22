require "test_helper"

class DocumentsTest < ActionDispatch::IntegrationTest
  test "requires a session" do
    get document_path(documents(:alice_flyer))
    assert_response :unauthorized
  end

  test "the owner reads a confidential document" do
    sign_in users(:alice)
    get document_path(documents(:alice_diary))

    assert_response :success
    assert_equal "Diary", response.parsed_body["title"]
  end

  test "a stranger cannot read a confidential document" do
    sign_in users(:bob)
    get document_path(documents(:alice_diary))
    assert_response :not_found

    get documents_path
    assert_equal [ "Flyer" ], response.parsed_body.map { |document| document["title"] }
  end

  test "only the owner or an admin may edit" do
    sign_in users(:bob)
    patch document_path(documents(:alice_flyer)), params: { document: { confidential: true } }
    assert_response :forbidden

    sign_in users(:root)
    patch document_path(documents(:alice_flyer)), params: { document: { confidential: true } }
    assert_response :success
    assert documents(:alice_flyer).reload.confidential?
  end

  private
    def sign_in(user)
      post session_path, params: { name: user.name }
      assert_response :no_content
    end
end
