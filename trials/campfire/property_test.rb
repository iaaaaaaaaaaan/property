require "test_helper"

class PropertyTest < ActionDispatch::IntegrationTest
  test "no sequence of actions breaks a property" do
    options = { depth: Integer(ENV.fetch("DEPTH", 1)), budget: Integer(ENV.fetch("BUDGET", 20_000)) }
    options[:page_limit] = Integer(ENV["PAGE_LIMIT"]) if ENV["PAGE_LIMIT"]
    options[:per_route]  = Integer(ENV["PER_ROUTE"])  if ENV["PER_ROUTE"]
    options[:leaf_pages] = Integer(ENV["LEAF_PAGES"]) if ENV["LEAF_PAGES"]
    options[:time_limit] = Integer(ENV["TIME_LIMIT"]) if ENV["TIME_LIMIT"]

    report = Property.explore(**options)
    puts report
    assert report.ok?
  end
end
