require "logger"
require "rails"
require "active_record/railtie"
require "active_job/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "actionpack/page_caching/railtie"
require "warm_cold"

# FIXED=1 is the same app without its planted caching bugs.
class Dummy < Rails::Application
  config.load_defaults 7.1
  config.root = File.expand_path("..", __dir__)
  config.eager_load = false
  config.secret_key_base = "x" * 64
  config.logger = Logger.new(File::NULL)
  config.hosts.clear
  config.action_dispatch.show_exceptions = :none
  config.action_controller.allow_forgery_protection = false
  config.action_controller.perform_caching = false
  config.cache_store = :null_store
  config.active_job.queue_adapter = :test
  config.active_support.deprecation = :silence
  config.x.fixed = ENV["FIXED"] == "1"
end
