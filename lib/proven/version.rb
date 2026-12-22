# frozen_string_literal: true

module Proven
  VERSION = "0.1.0"

  # The Rails lines on which Proven itself is checked against a real app (bin/verify).
  # On any other line it still runs, and says that it was never checked there.
  VERIFIED_RAILS = %w[8.0 8.1].freeze

  def self.verified_rails?
    VERIFIED_RAILS.include?(Rails.gem_version.segments.first(2).join("."))
  end
end
