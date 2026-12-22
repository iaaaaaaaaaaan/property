ENV["RAILS_ENV"] = "test"
require_relative "../config/environment"
require "rspec/rails"

RSpec.describe "A page without a cache", type: :request do
  it "is open to people who are signed in" do
    post "/session", params: { user_id: User.create!(name: "Ann").id }
    get "/plain"
    expect(response).to be_ok
  end
end
