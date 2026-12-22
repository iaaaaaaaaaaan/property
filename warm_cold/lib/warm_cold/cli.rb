require "open3"
require "optparse"
require "warm_cold/log"
require "warm_cold/plan"
require "warm_cold/report"

module WarmCold
  class CLI
    def initialize(arguments)
      parser = OptionParser.new do |options|
        options.banner = "Usage: warm_cold [--record] [--since REF] [--budget SECONDS] [-- tests to record]"
        options.on("--record", "Run the suite again to learn its pages and writes") { @record = true }
        options.on("--since REF", "Only compare what the files changed since REF can affect") { |ref| @since = ref }
        options.on("--budget SECONDS", Integer, "Stop comparing after this long, and say what was left out") { |seconds| @budget = seconds }
      end
      @tests = parser.parse(arguments)
    end

    def run
      changed = changed_files if @since
      record(changed) or return 1
      plan = Plan.new(pages:, writes: Log.read("writes"), changed: changed&.reject { |file| test?(file) })
      check(plan)
      report = Report.new(findings: Log.read("findings"), comparisons: Log.read("comparisons"), errors: Log.read("errors"), plan:, pages:)
      puts report
      report.ok? ? 0 : 1
    end

    private
      def pages = Page.load(Log.read("pages"))
      def test?(file) = file.start_with?("spec/", "test/")
      def rspec? = Dir.exist?("spec")

      def record(changed)
        Log.clear("errors")
        if @record || Log.read("pages").empty?
          Log.clear("pages", "writes")
          drive("record", @tests) or warn_about_failures
        elsif (tests = changed.to_a.select { |file| file.end_with?("_spec.rb", "_test.rb") && File.exist?(file) }).any?
          forget(tests)
          drive("record", tests) or warn_about_failures
        end
        Log.read("pages").any? or puts("FAILED: no page was recorded. The end of #{log("record")}:", File.exist?(log("record")) ? File.readlines(log("record")).last(15) : [])
      end

      def warn_about_failures
        summary = File.readlines(log("record")).grep(/\d+ (examples?|runs?), /).last&.strip
        puts "   #{summary || "The suite did not finish"}. What a failing example skips is not compared: see #{log("record")}."
      end

      # Example ids move when a test file changes.
      def forget(tests)
        %w[ pages writes ].each { |name| Log.replace(name, Log.read(name).reject { |row| tests.any? { |test| row["spec"].to_s.delete_prefix("./").start_with?(test) } }) }
      end

      def check(plan)
        Log.clear("plan", "findings", "comparisons")
        Log.append("plan", plan.to_h(budget: @budget))
        drive("check", plan.specs) if plan.specs.any?
      end

      # The suite only drives the app here. Replays disturb what tests count, so their own result means nothing in these runs.
      def drive(mode, tests)
        started = Time.now
        print "#{mode}ing with #{tests.empty? ? "the whole suite" : "#{tests.size} tests"}... "
        FileUtils.mkdir_p(Log::DIRECTORY)
        passed = system({ "WARM_COLD" => mode, "RAILS_ENV" => "test" }, *(rspec? ? %w[ bundle exec rspec ] : %w[ bin/rails test ]), *tests, out: log(mode), err: [ :child, :out ])
        puts "#{(Time.now - started).round} s"
        passed
      end

      def log(mode) = File.join(Log::DIRECTORY, "#{mode}.log")

      def changed_files
        files, status = Open3.capture2("git", "diff", "--name-only", "--relative", "#{@since}...")
        status.success? or abort("warm_cold: git does not know #{@since}")
        files.lines(chomp: true)
      end
  end
end
