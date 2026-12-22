# frozen_string_literal: true

require "active_support/testing/time_helpers"

module Proven
  # The clock the app sees while a proof runs. It stands still, exactly like
  # +freeze_time+ in a Rails test, and only moves when an action says so with
  # +travel+ / +travel_to+. The reading is part of every explored state.
  class Clock
    include ActiveSupport::Testing::TimeHelpers

    # Stops the clock at exactly +time+ (Rails would otherwise drop the fraction of
    # a second, and a state could not be put back exactly as it was).
    def set(time)
      travel_to(time, with_usec: true)
    end

    # Seconds since the epoch, as an exact number.
    def reading
      Time.now.to_r
    end

    # False once something has let the real clock back in: a clock that runs does
    # not give the same reading twice. (No waiting here; this runs after every block.)
    def stopped?
      first = Time.now
      Time.now
      first == Time.now
    end

    def self.time_at(reading)
      Time.at(reading).utc
    end

    def release
      travel_back
    end
  end
end
