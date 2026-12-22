require_relative "lib/warm_cold/version"

Gem::Specification.new do |spec|
  spec.name = "warm_cold"
  spec.version = WarmCold::VERSION
  spec.authors = [ "Ian" ]
  spec.summary = "Finds pages your Rails app keeps serving from the cache after the data behind them changed."
  spec.description = "Replays the writes your own tests send and compares every cached page with the same page rendered from an empty cache."
  spec.required_ruby_version = ">= 3.2"
  spec.files = Dir["lib/**/*.rb", "exe/*", "README.md"]
  spec.bindir = "exe"
  spec.executables = [ "warm_cold" ]
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.add_dependency "actionpack", ">= 7.1"
  spec.add_dependency "activejob", ">= 7.1"
  spec.add_dependency "activerecord", ">= 7.1"
  spec.add_dependency "railties", ">= 7.1"
end
