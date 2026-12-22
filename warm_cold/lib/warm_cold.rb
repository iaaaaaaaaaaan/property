require "warm_cold/version"

# Does nothing unless WARM_COLD is set, which only the warm_cold command does.
module WarmCold
  class << self
    attr_reader :next_viewer_block

    def mode = ENV["WARM_COLD"]

    # Someone else who may open the same pages. The block gets an integration session to sign in with,
    # and may return request headers instead. Lives in config/warm_cold.rb.
    #
    #   WarmCold.next_viewer do |session|
    #     user = FactoryBot.create(:user)
    #     session.post "/login", params: { email: user.email, password: user.password }
    #   end
    def next_viewer(&block) = @next_viewer_block = block
  end
end

if WarmCold.mode
  # Started before the app loads its own code, so that every request knows which files it ran.
  if WarmCold.mode == "record"
    require "coverage"
    Coverage.start(lines: true) unless Coverage.running?
  end

  require "warm_cold/railtie"
end
