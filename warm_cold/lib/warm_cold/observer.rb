require "set"
require "action_controller"
require "action_dispatch"
require "active_job"
require "active_record"
require "warm_cold/log"
require "warm_cold/diff"
require "warm_cold/store"
require "warm_cold/world"
require "warm_cold/trace"
require "warm_cold/page"
require "warm_cold/browser"
require "warm_cold/write"
require "warm_cold/comparison"
require "warm_cold/recorder"
require "warm_cold/checker"

module WarmCold
  # Stands in front of the app, so it sees integration tests, request specs and Capybara's rack_test alike.
  module Observer
    module Hook
      def call(env) = Observer.observe(env) { super(env) }
    end

    # Page caching (actionpack-page_caching) writes files to public/, where the suite and the developer would find them.
    module NoPageFiles
      def cache_page(...) = (super unless Observer.aside?)
    end

    class << self
      def aside? = @aside

      def install(app)
        Browser.app = app
        Trace.install
        ActiveJob::Base.singleton_class.prepend(World::QueueSwap)
        [ ActionController::Base, ActionController::Base.singleton_class ].each { |target| target.prepend(NoPageFiles) if target.method_defined?(:cache_page) }
        @worker = WarmCold.mode == "record" ? Recorder.new : Checker.new
        app.singleton_class.prepend(Hook)
      end

      def observe(env, &serve)
        return serve.call if aside?
        @worker.observe(Request.capture(env), env, &serve)
      end

      # Everything the gem does itself: not observed, leaves no jobs, mails or logins behind, never fails the test.
      def aside
        @aside, logins = true, Browser.pending_logins.dup
        World.quietly { yield }
      rescue World::HARMLESS => error
        Log.append("errors", spec:, error: "#{error.class}: #{error.message.lines.first&.strip}", at: error.backtrace.to_a.grep(%r{#{Regexp.escape(Rails.root.to_s)}/|warm_cold/lib}).first(8))
      ensure
        Browser.pending_logins.replace(logins)
        @aside = false
      end

      # How to run the current example again.
      def spec
        return RSpec.current_example.id if defined?(RSpec) && RSpec.respond_to?(:current_example) && RSpec.current_example
        place = caller_locations.find { |location| location.path.start_with?(Rails.root.join("test").to_s) && location.path.end_with?("_test.rb") }
        place && "#{place.path.delete_prefix("#{Rails.root}/")}:#{place.lineno}"
      end
    end
  end
end
