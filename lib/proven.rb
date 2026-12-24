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

  class << self
    # The proof files: the ones that have been read (or are being read) and the
    # ones a proof was written in. A proof file is code of the app wherever it
    # lies: what it draws at random, the clocks it asks, the programs it runs are
    # noted like those of a model. (The proof files of an app lie in its
    # test/proofs. One that is given from elsewhere is treated no differently.)
    # Kept here, where asking loads nothing: it is asked from inside the doors.
    def proof_files
      @proof_files ||= {}
    end

    def proof_file?(path)
      !path.nil? && proof_files.key?(path)
    end
  end

  autoload :Proof, "proven/proof"
  autoload :Domain, "proven/domain"
  autoload :Values, "proven/values"
  autoload :Doors, "proven/doors"
  autoload :Clock, "proven/clock"
  autoload :Chance, "proven/chance"
  autoload :Tokens, "proven/tokens"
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
