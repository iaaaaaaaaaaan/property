# frozen_string_literal: true

require "active_support/testing/time_helpers"

module Proven
  # The clock the app sees while a proof runs. It stands still, exactly like
  # +freeze_time+ in a Rails test, and only moves when an action says so with
  # +travel+ / +travel_to+. The reading is part of every explored state.
  class Clock
    include ActiveSupport::Testing::TimeHelpers

    def set(time)
      travel_to(time)
    end

    # Seconds since the epoch, as an exact number.
    def reading
      Time.now.to_r
    end

    def self.time_at(reading)
      Time.at(reading).utc
    end

    def release
      travel_back
    end
  end
end
