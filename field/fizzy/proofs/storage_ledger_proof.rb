require_relative "fizzy_world"

# 저장 용량 장부: 파일이 붙고 떨어질 때마다 storage_entries에 한 줄씩 적히고, 나중에 도는 작업(Storage::MaterializeJob)이 아직 더하지 않은
# 줄들을 합계(storage_totals.bytes_stored)에 더한다. "어디까지 더했는가"를 시각이 아니라 id의 크기로 기억한다(last_entry_id = maximum(:id)).
# 작업이 다 끝났을 때 합계가 장부와 다르면, 용량 제한이 틀린 숫자로 걸린다.
#
# 이 세계의 올리기들은 모두 같은 초에 일어난다. Proven은 같은 초에 만든 id들의 순서를 무작위로 본다(실제로는 같은 밀리초에 만든 id들만 그렇다).
class StorageLedgerProof < Proven::Proof
  include FizzyWorld

  opaque_tokens

  setup do
    @account, = create_account
  end

  action :record, delta: [ 1, 10 ] do |delta:|
    Storage::Entry.record(delta: delta, operation: "attach", account: @account)
  end

  bound("장부는 2줄까지") { Storage::Entry.count <= 2 }

  always "기다리는 작업이 없으면 합계는 장부와 같다" do
    pending_jobs.any? || Account.find(@account.id).bytes_used == Storage::Entry.sum(:delta)
  end

  sometimes("두 줄이 모두 더해진다") { pending_jobs.none? && Storage::Entry.count == 2 }
end
