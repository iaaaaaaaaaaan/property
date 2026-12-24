# 증명 파일의 블록을 Proven 없이 실행하기 위한 껍데기. Proven::Proof라는 이름만 여기서 정의하고, Proven의 코드는 한 줄도 로드하지 않는다.
require_relative "support"
require "minitest"
require "minitest/assertions"
require "active_support/testing/assertions"
require "active_support/testing/time_helpers"

module Proven
  class Proof
    include Minitest::Assertions, ActiveSupport::Testing::Assertions, ActiveSupport::Testing::TimeHelpers
    include ActionDispatch::Integration::Runner, ActiveJob::TestHelper, ActionMailer::TestHelper
    attr_writer :assertions
    def assertions = @assertions ||= 0
    def app = Rails.application
    # (Proven에서와 같이, 기다리는 작업의 클래스 이름들이다.)
    def pending_jobs = ActiveJob::Base.queue_adapter.enqueued_jobs.map { |entry| entry["job_class"] }
    def queue_adapter = ActiveJob::Base.queue_adapter

    class << self
      attr_reader :proofs, :d
      def inherited(klass)
        super
        klass.instance_variable_set(:@d, { setup: [], action: [], bound: [], always: [], sometimes: [], step: [] })
        (Proof.instance_variable_get(:@proofs) || Proof.instance_variable_set(:@proofs, [])) << klass
      end
      def setup(&block) = d[:setup] << block
      def action(name, **domains, &block) = d[:action] << [ name, domains, block ]
      def bound(name, &block) = d[:bound] << [ name, block ]
      def always(name, &block) = d[:always] << [ name, block ]
      def sometimes(name, &block) = d[:sometimes] << [ name, block ]
      def every_step(name, watch:, &block) = d[:step] << [ name, watch, block ]
      def opaque_tokens = nil
      def clock(*) = nil
      def budget(**) = nil
    end
  end
end
