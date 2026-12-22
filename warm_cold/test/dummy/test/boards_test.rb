ENV["RAILS_ENV"] = "test"
require_relative "../config/environment"
require "rails/test_help"

class BoardsTest < ActionDispatch::IntegrationTest
  setup do
    post "/session", params: { user_id: User.create!(name: "Ann").id }
    Current.request_source = "test"
    @board = Board.create!(name: "Launch")
    @board.cards.create!(title: "Write the copy")
  end

  test "shows the board" do
    get board_path(@board)
    assert_includes response.body, "Launch"
    assert_equal "test", Current.request_source
    assert_kind_of ActiveSupport::Cache::NullStore, BoardsController.cache_store
  end

  test "moves" do
    patch move_board_path(@board), params: { position: 7 }
    assert_equal 7, @board.reload.position
  end
end
