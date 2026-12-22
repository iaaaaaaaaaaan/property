require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "open3"

# Runs the command against a copy of a small app, the way someone would.
class WarmColdTest < Minitest::Test
  parallelize_me!

  def test_finds_what_goes_stale_when_every_example_makes_its_own_records
    App.open do |app|
      output, status = app.warm_cold
      assert_equal 1, status, output
      assert_match(/fragment cards\/_card, key cards\/.*\n   after BoardsController#update: GET \/boards\/\{boards.slug\}\/cards/, output)
      assert_match(/served  <small>on Launch<\/small>\n     fresh   <small>on Relaunch<\/small>/, output)
      assert_match(/BoardsController#show answers 304 Not Modified\n   after BoardsController#move/, output)
      assert_match(/fragment cards\/index, key toolbar\/boards\/.*\n   for someone else after the first viewer/, output)
      assert_match(/Old on purpose, not counted.*\n   cache key stats: 300 s/, output)
      assert_match(/cache key front\n   after BoardsController#update: GET \/front/, output)
      assert_match(/FAILED: 4 cached things go stale/, output)
      refute_match(/cache key menu|\/plain|Error in warm_cold/, output)
    end
  end

  def test_is_quiet_about_the_same_app_without_the_bugs
    App.open do |app|
      output, status = app.warm_cold env: { "FIXED" => "1" }
      assert_equal 0, status, output
      assert_match(/OK: every compared page matches a fresh render/, output)
    end
  end

  def test_fails_when_nothing_was_compared
    App.open do |app|
      output, status = app.warm_cold "--", "spec/plain_spec.rb"
      assert_equal 1, status, output
      assert_match(/FAILED: none of the 1 pages your suite opens uses a cache/, output)
      refute_match(/checking/, output)
    end
  end

  def test_shows_why_the_suite_did_not_start
    App.open do |app|
      app.write "spec/boards_spec.rb", "raise 'no database here'"
      output, status = app.warm_cold
      assert_equal 1, status, output
      assert_match(/FAILED: no page was recorded.*no database here/m, output)
    end
  end

  def test_compares_only_what_a_change_can_affect
    App.open do |app|
      app.commit "start"
      app.warm_cold
      app.write "app/controllers/boards_controller.rb", "#{app.read("app/controllers/boards_controller.rb")}# changed\n"
      app.write "app/jobs/unused_job.rb", "class UnusedJob < ActiveJob::Base; end\n"
      app.commit "change a controller"
      output, = app.warm_cold "--since", "HEAD~1"
      assert_match(/BoardsController#show answers 304/, output)
      assert_match(/Changed files that no request in the suite runs: app\/jobs\/unused_job.rb/, output)

      app.write "app/views/cards/_card.html.erb", "#{app.read("app/views/cards/_card.html.erb")}\n"
      app.commit "change a view"
      output, = app.warm_cold "--since", "HEAD~1"
      assert_match(/fragment cards\/_card/, output)
      refute_match(/answers 304/, output)
    end
  end

  def test_says_what_a_budget_left_out
    App.open do |app|
      output, = app.warm_cold "--budget", "0"
      assert_match(/Out of budget: \d+ comparisons not made/, output)
    end
  end

  def test_runs_minitest
    App.open do |app|
      app.remove "spec"
      output, status = app.warm_cold
      assert_equal 1, status, output
      assert_match(/BoardsController#show answers 304 Not Modified/, output)
      assert_match(/example test\/boards_test.rb:\d+/, output)
      assert_match(/ 0 failures, 0 errors/, app.read("tmp/warm_cold/record.log"))
    end
  end

  def test_writes_nothing_outside_its_own_directory
    App.open do |app|
      app.commit "start"
      app.warm_cold
      assert_empty app.run("git", "status", "--short").first
    end
  end

  def test_leaves_the_suite_alone_without_the_command
    App.open do |app|
      output, status = app.run "bundle", "exec", "rspec", "spec/boards_spec.rb"
      assert_equal 0, status, output
      refute app.exist?("tmp/warm_cold")
    end
  end

  def test_says_when_the_suite_fails_while_recording
    App.open do |app|
      app.write "spec/broken_spec.rb", 'RSpec.describe("broken", type: :request) { it("breaks") { get "/plain"; expect(1).to eq(2) } }'
      output, = app.warm_cold "--", "spec/broken_spec.rb"
      assert_match(/1 example, 1 failure\. What a failing example skips is not compared/, output)
    end
  end

  class App
    SOURCE = File.expand_path("dummy", __dir__)
    COMMAND = File.expand_path("../exe/warm_cold", __dir__)

    def self.open
      Dir.mktmpdir do |directory|
        FileUtils.cp_r("#{SOURCE}/.", directory)
        yield new(directory)
      end
    end

    def initialize(directory) = @directory = directory

    def warm_cold(*arguments, env: {}) = run("bundle", "exec", COMMAND, *arguments, env:)

    def run(*command, env: {})
      output, status = Open3.capture2e(env, *command, chdir: @directory)
      [ output, status.exitstatus ]
    end

    def commit(message)
      run("git", "init", "-q") unless exist?(".git")
      write ".gitignore", "tmp\n"
      run("git", "add", "-A")
      run("git", "-c", "user.name=test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false", "commit", "-qm", message)
    end

    def write(path, text) = File.write(File.join(@directory, path), text)
    def read(path) = File.read(File.join(@directory, path))
    def remove(path) = FileUtils.rm_r(File.join(@directory, path))
    def exist?(path) = File.exist?(File.join(@directory, path))
  end
end
