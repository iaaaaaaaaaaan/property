require "json"
require "fileutils"

module WarmCold
  # One JSON file per process, so parallel test workers never share one.
  class Log
    DIRECTORY = ENV.fetch("WARM_COLD_DIR", "tmp/warm_cold")

    def self.append(name, row)
      FileUtils.mkdir_p(DIRECTORY)
      File.open(File.join(DIRECTORY, "#{name}.#{Process.pid}.jsonl"), "a") { |file| file.puts(JSON.generate(row)) }
    end

    def self.read(name) = files(name).flat_map { |file| File.readlines(file).map { |line| JSON.parse(line) } }

    def self.clear(*names) = names.each { |name| FileUtils.rm_f(files(name)) }

    def self.replace(name, rows)
      clear(name)
      rows.each { |row| append(name, row) }
    end

    def self.files(name) = Dir[File.join(DIRECTORY, "#{name}.*.jsonl")].sort
  end
end
