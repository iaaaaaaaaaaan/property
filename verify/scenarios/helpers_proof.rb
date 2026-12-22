# Rails 통합 테스트에서 흔히 쓰는 도우미가 증명 블록 안에도 있는가?
class HelpersProof < Proven::Proof
  HELPERS = %i[
    assert_not_equal assert_not_nil assert_not_empty assert_not_includes assert_no_match assert_not_same
    assert_not_predicate assert_not_respond_to assert_not_kind_of assert_not_instance_of assert_not_in_delta
    assert_raise assert_not assert_difference assert_no_difference assert_changes assert_no_changes assert_nothing_raised
    freeze_time travel_back unfreeze_time
    assert_emails assert_no_emails assert_enqueued_emails
    assert_enqueued_jobs assert_no_enqueued_jobs assert_enqueued_with assert_performed_jobs perform_enqueued_jobs
    fixture_file_upload file_fixture
    assert_select assert_dom assert_redirected_to follow_redirect! assert_response open_session
    assert_queries_count assert_no_queries
    assert_error_reported assert_no_error_reported assert_deprecated assert_not_deprecated
    stub_const
  ].freeze

  setup { @user = User.create!(name: "a") }

  action :probe do
    missing = HELPERS.reject { |name| respond_to?(name, true) }
    assert_empty missing, "통합 테스트에는 있는데 증명 블록에는 없는 도우미"

    assert_difference -> { User.count }, 0 do
      assert_no_changes -> { @user.reload.name } do
        assert_queries_count(1) { User.count }
      end
    end
    assert_nothing_raised { @user.reload }
    assert_no_enqueued_jobs { User.count }
  end
end
