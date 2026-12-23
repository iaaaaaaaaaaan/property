# frozen_string_literal: true

require "proven/version"

# Loading this file must not change how the host app behaves: it only defines
# constants. Everything that touches Rails is loaded when a proof actually runs.
module Proven
  class Error < StandardError; end

  # The proof file itself is wrong (bad arguments, missing block, ...).
  class DefinitionError < Error; end

  # An honest verdict cannot be produced in this setup, so we refuse to run.
  class Unsupported < Error; end

  # A block of the proof did not come back within the time limit.
  class Stuck < Unsupported; end

  # One of the engine's own invariants broke. Never reported as a verdict.
  class EngineError < Error; end

  autoload :Proof, "proven/proof"
  autoload :Domain, "proven/domain"
  autoload :Values, "proven/values"
  autoload :Clock, "proven/clock"
  autoload :Chance, "proven/chance"
  autoload :Timeline, "proven/timeline"
  autoload :Database, "proven/database"
  autoload :Snapshot, "proven/snapshot"
  autoload :Runtime, "proven/runtime"
  autoload :Child, "proven/child"
  autoload :Explorer, "proven/explorer"
  autoload :Verdict, "proven/verdict"
  autoload :Result, "proven/result"
  autoload :Report, "proven/report"
  autoload :Runner, "proven/runner"
  autoload :CLI, "proven/cli"

  module Store
    autoload :Sqlite, "proven/store/sqlite"
  end
end
