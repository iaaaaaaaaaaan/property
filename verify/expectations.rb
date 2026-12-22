# frozen_string_literal: true

# bin/verify가 기대하는 결과. 판정이 달라지면 검증이 실패한다.

# 올바른 앱(verify/app)에서 나와야 하는 판정.
BASELINE = {
  "TransferProof" => {
    "잔액은 음수가 되지 않는다" => "proved_within_bounds",
    "돈은 생기지도 사라지지도 않는다" => "proved_within_bounds",
    "이체가 실제로 일어난다" => "proved"
  },
  "OrderProof" => {
    "재고는 음수가 되지 않는다" => "proved_within_bounds",
    "재고와 취소되지 않은 주문 수량을 합치면 언제나 처음 재고(2)다" => "proved_within_bounds",
    "배송된 주문은 취소되지 않는다" => "proved_within_bounds",
    "주문 수량은 언제나 1 이상이다" => "proved_within_bounds",
    "주문이 배송까지 간다" => "proved",
    "취소한 뒤 재고가 모두 돌아온다" => "proved"
  },
  "DocumentAccessProof" => {
    "문서의 주인은 바뀌지 않는다" => "proved",
    "비공개 문서가 공개로 바뀔 수 있다" => "proved",
    "행동 read 안의 단언은 언제나 통과한다" => "proved",
    "행동 list 안의 단언은 언제나 통과한다" => "proved",
    "행동 set_confidential 안의 단언은 언제나 통과한다" => "proved"
  }
}.freeze

# 일부러 심는 버그. 앱의 복사본에서 change의 앞쪽 글자를 뒤쪽으로 바꾼 뒤(정확히 한 군데여야 한다)
# 해당 증명을 돌리면, refutes에 적힌 성질이 재현된 반례와 함께 깨져야 한다.
PLANTED = [
  {
    name: "자기 자신에게 이체하면 돈이 생김",
    file: "app/services/transfer_funds.rb",
    change: [%(    raise Rejected, "cannot transfer to the same account" if @source_id == @destination_id\n), ""],
    proof: "transfer_proof.rb", reenact: "transfer.rb",
    refutes: "돈은 생기지도 사라지지도 않는다"
  },
  {
    name: "잔액 검사를 빠뜨림",
    file: "app/services/transfer_funds.rb",
    change: [%(      raise Rejected, "insufficient funds" if source.balance < @amount\n), ""],
    proof: "transfer_proof.rb", reenact: "transfer.rb",
    refutes: "잔액은 음수가 되지 않는다"
  },
  {
    name: "음수 금액 이체를 받아 줌",
    file: "app/services/transfer_funds.rb",
    change: ["unless @amount.is_a?(Integer) && @amount.positive?", "unless @amount.is_a?(Integer)"],
    proof: "transfer_proof.rb", reenact: "transfer.rb",
    refutes: "잔액은 음수가 되지 않는다"
  },
  {
    name: "취소를 두 번 하면 재고가 두 번 돌아옴",
    file: "app/models/order.rb",
    change: [%(      raise InvalidTransition, "cannot cancel a \#{status} order" unless pending? || paid?\n), ""],
    proof: "order_proof.rb", reenact: "order.rb",
    refutes: "재고와 취소되지 않은 주문 수량을 합치면 언제나 처음 재고(2)다"
  },
  {
    name: "배송된 주문도 취소됨",
    file: "app/models/order.rb",
    change: [%(order" unless pending? || paid?), %(order" if cancelled?)],
    proof: "order_proof.rb", reenact: "order.rb",
    refutes: "배송된 주문은 취소되지 않는다"
  },
  {
    name: "재고 검사를 빠뜨림",
    file: "app/models/order.rb",
    change: [%(      raise OutOfStock, "only \#{product.stock} left" if product.stock < quantity\n), ""],
    proof: "order_proof.rb", reenact: "order.rb",
    refutes: "재고는 음수가 되지 않는다"
  },
  {
    name: "수량 0인 주문을 받아 줌",
    file: "app/models/order.rb",
    change: ["numericality: { only_integer: true, greater_than: 0 }", "numericality: { only_integer: true, greater_than_or_equal_to: 0 }"],
    proof: "order_proof.rb", reenact: "order.rb",
    refutes: "주문 수량은 언제나 1 이상이다"
  },
  {
    name: "문서 보기에서 권한 검사를 빠뜨림",
    file: "app/controllers/documents_controller.rb",
    change: [
      %(    # 404 rather than 403, so that a stranger cannot tell which ids exist.\n    return head :not_found unless document.visible_to?(current_user)\n),
      ""
    ],
    proof: "document_access_proof.rb", reenact: "document_access.rb",
    refutes: "행동 read 안의 단언은 언제나 통과한다"
  },
  {
    name: "문서 목록이 비공개 문서를 흘림",
    file: "app/models/document.rb",
    change: ["user.admin? ? all : where(confidential: false).or(where(owner: user))", "all"],
    proof: "document_access_proof.rb", reenact: "document_access.rb",
    refutes: "행동 list 안의 단언은 언제나 통과한다"
  },
  {
    name: "남의 공개 문서를 고칠 수 있음",
    file: "app/controllers/documents_controller.rb",
    change: [%(    return head :forbidden unless document.editable_by?(current_user)\n), ""],
    proof: "document_access_proof.rb", reenact: "document_access.rb",
    refutes: "행동 set_confidential 안의 단언은 언제나 통과한다"
  }
].freeze

# 설정이 다른 앱. 복사본의 설정을 바꾼 뒤에도 같은 판정이 나오고, 심은 버그도 그대로 잡아야 한다.
VARIANTS = [
  {
    name: "테스트를 실행기로 감싸지 않는 앱(executor_around_test_case = false)",
    file: "config/environments/test.rb",
    change: ["Rails.application.configure do\n", "Rails.application.configure do\n  config.active_support.executor_around_test_case = false\n"],
    proofs: %w[DocumentAccessProof OrderProof],
    planted: ["문서 보기에서 권한 검사를 빠뜨림", "취소를 두 번 하면 재고가 두 번 돌아옴"]
  }
].freeze

# 정직함 시나리오. 올바른 앱을 상대로 일부러 곤란한 증명을 돌린다.
# 핵심은 "증명됨"이 나오면 안 되는 곳에서 나오지 않는 것.
SCENARIOS = [
  {
    file: "endless_proof.rb", exit: 2,
    why: "끝없이 늘어나는 세계는 한도에서 멈추고 모름이라고 한다",
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: "한도에 닿았습니다"
  },
  {
    file: "hidden_state_proof.rb", exit: 2,
    why: "DB 밖에 숨은 상태에 따라 결과가 달라지면, 닫혀도 증명됐다고 하지 않는다",
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: "다시 실행했더니 결과가 달랐습니다"
  },
  {
    file: "random_proof.rb", exit: 2,
    why: "무작위 값에 기대는 행동은 모름이라고 한다",
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" }
  },
  {
    file: "random_setup_proof.rb", exit: 2,
    why: "실행할 때마다 달라지는 setup은 모름이라고 한다",
    verdicts: { "사용자가 있다" => "unknown" },
    says: "setup이 실행할 때마다 다른 상태"
  },
  {
    file: "raising_action_proof.rb", exit: 2,
    why: "행동이 예상 못 한 예외로 끝나면 증명됐다고 하지 않는다",
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: "예외로 끝났습니다"
  },
  {
    file: "writing_check_proof.rb", exit: 2,
    why: "확인 블록이 DB에 쓰려 하면 막고 모름이라고 한다",
    verdicts: { "계좌가 있다" => "unknown" },
    says: "읽기만 해야"
  },
  {
    file: "broken_check_proof.rb", exit: 2,
    why: "확인 블록이 예외를 내면 참도 거짓도 아닌 모름이다",
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: "확인 블록이 예외로 끝났습니다"
  },
  {
    file: "empty_world_proof.rb", exit: 2,
    why: "범위가 시작 상태부터 배제하면(확인할 세계가 없으면) 증명됐다고 하지 않는다",
    verdicts: { "아무 계좌도 없다" => "unknown" },
    says: "확인할 세계가 없습니다"
  },
  {
    file: "impossible_proof.rb", exit: 1,
    why: "일어날 수 있다고 적었지만 닫힌 세계 어디에서도 일어나지 않으면 거짓이라고 한다",
    verdicts: { "잔액이 100이 된다" => "refuted", "잔액은 음수가 되지 않는다" => "proved" }
  },
  {
    file: "deep_bug_proof.rb", exit: 2, options: ["--max-states", "4"],
    why: "한도보다 깊은 곳의 버그: 거기까지 못 갔으면 증명됨이 아니라 모름이다",
    verdicts: { "카운터는 6보다 작다" => "unknown" }
  },
  {
    file: "deep_bug_proof.rb", exit: 1,
    why: "같은 버그: 한도가 넉넉하면 반례로 잡는다",
    verdicts: { "카운터는 6보다 작다" => "refuted" }
  },
  {
    file: "vanishing_proof.rb", exit: 2,
    why: "탐색 중에만 나타나고 처음부터 다시 실행하면 사라지는 것은 반례로 보고하지 않는다",
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: "재현되지 않았습니다"
  },
  {
    file: "jobs_proof.rb", exit: 2,
    why: "큐에 들어간 작업이 나중에 할 일은 아직 탐색하지 못하므로 모름이라고 한다",
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: "Active Job"
  },
  {
    file: "frozen_clock_proof.rb", exit: 0,
    why: "시계는 멈춰 있어서, 시각을 기록하는 행동도 닫히고 증명된다",
    verdicts: { "기록된 시각은 멈춘 시계의 시각이다" => "proved", "시각이 기록된다" => "proved" }
  },
  {
    file: "still_world_proof.rb", exit: 0,
    why: "아무것도 움직이지 않는 세계에서는 증명됨이 시작 상태 하나에 대한 말임을 알린다",
    verdicts: { "잔액은 음수가 되지 않는다" => "proved" },
    says: "한 발짝도 움직이지 않았습니다"
  }
].freeze
