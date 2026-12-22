require "rails/railtie"

module WarmCold
  class Railtie < Rails::Railtie
    config.after_initialize do |app|
      require "warm_cold/observer"
      Observer.install(app)
      config = app.root.join("config/warm_cold.rb")
      load config if config.exist?
    end
  end
end
