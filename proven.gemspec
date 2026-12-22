# frozen_string_literal: true

require_relative "lib/proven/version"

Gem::Specification.new do |spec|
  spec.name = "proven"
  spec.version = Proven::VERSION
  spec.authors = ["proven contributors"]
  spec.summary = "Rails 8 앱에서 항상 참이어야 하는 것을 Ruby로 적으면, 증명하거나 반례를 보여 주는 검증 도구"
  spec.description = <<~TEXT
    테스트를 쓰듯 "이 앱에서 항상 참이어야 하는 것"을 적으면, 실제 앱 코드를 가능한 모든 경우에 대해
    실행해서 증명됨 / 반례 / 모름 가운데 하나로 정직하게 판정합니다.
  TEXT
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.files = Dir["lib/**/*.rb", "exe/*", "README.md", "NOTES.md"]
  spec.bindir = "exe"
  spec.executables = ["proven"]
  spec.require_paths = ["lib"]

  # Rails 8 이상만 지원합니다. 그 아래 버전을 위한 호환 코드는 두지 않습니다.
  spec.add_dependency "railties", ">= 8.0"
  spec.add_dependency "activerecord", ">= 8.0"
end
