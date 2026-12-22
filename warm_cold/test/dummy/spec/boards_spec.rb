ENV["RAILS_ENV"] = "test"
require_relative "../config/environment"
require "rspec/rails"

RSpec.configure { |config| config.use_transactional_fixtures = true }

RSpec.describe "Boards", type: :request do
  # Different records in every example, the way factories make them.
  let(:board) { Board.create!(name: "Launch").tap { |board| board.cards.create!(title: "Write the copy") } }

  before { post "/session", params: { user_id: User.create!(name: "Ann").id } }

  it("shows the board") { get board_path(board); expect(response.body).to include("Launch") }
  it("lists cards") { get board_cards_path(board); expect(response.body).to include("Write the copy") }
  it("has a menu") { board; get "/menu"; expect(response.body).to eq("Launch") }
  it("has stats") { board; get "/stats", params: { days: 7 }, as: :json; expect(response.body).to eq("Launch") }
  it("has a page without a cache") { get "/plain"; expect(response).to be_ok }

  it("has a front page for visitors") { reset!; board; get "/front"; expect(response.body).to eq("Boards: Launch") }

  it("renames") { patch board_path(board), params: { board: { name: "Relaunch" } }; expect(board.reload.name).to eq("Relaunch") }
  it("moves") { patch move_board_path(board), params: { position: 7 }; expect(board.reload.position).to eq(7) }

  it "adds a card once" do
    expect { post board_cards_path(board), params: { title: "Ship it" } }.to change { board.cards.count }.by(1)
    expect(ActiveJob::Base.queue_adapter.enqueued_jobs.count { |job| job["job_class"] == "CountJob" }).to be >= 1
  end
end
