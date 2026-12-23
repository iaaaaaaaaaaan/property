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
    "포인트는 적립이 기록된 주문의 수량을 합친 것과 같다" => "proved_within_bounds",
    "취소된 주문에는 적립 기록이 없다" => "proved_within_bounds",
    "포인트가 적립된다" => "proved",
    "주문이 배송까지 간다" => "proved",
    "취소한 뒤 재고가 모두 돌아온다" => "proved"
  },
  "DocumentAccessProof" => {
    "문서의 주인은 바뀌지 않는다" => "proved",
    "비공개 문서가 공개로 바뀔 수 있다" => "proved",
    "행동 read 안의 단언은 언제나 통과한다" => "proved",
    "행동 list 안의 단언은 언제나 통과한다" => "proved",
    "행동 set_confidential 안의 단언은 언제나 통과한다" => "proved"
  },
  "WithdrawProof" => {
    "잔액은 음수가 되지 않는다" => "proved",
    "빠져나간 돈은 빠짐없이 감사 기록에 남는다" => "proved",
    "잔액이 0이 된다" => "proved",
    "행동 withdraw 안의 단언은 언제나 통과한다" => "proved"
  },
  "CouponProof" => {
    "쿠폰은 한도보다 많이 쓰이지 않는다" => "proved_within_bounds",
    "쿠폰이 한도까지 쓰인다" => "proved",
    "지웠던 쿠폰이 한도까지 쓰인 채로 남는다" => "proved",
    "행동 redeem 안의 단언은 언제나 통과한다" => "proved_within_bounds"
  },
  "SessionProof" => {
    "로그인한 사람만 문서 목록을 받는다" => "proved",
    "낯선 사람이 로그인해 있다" => "proved",
    "행동 log_in 안의 단언은 언제나 통과한다" => "proved",
    "행동 log_out 안의 단언은 언제나 통과한다" => "proved",
    "행동 read 안의 단언은 언제나 통과한다" => "proved"
  },
  "FulfillmentProof" => {
    "기다리는 결제 주문보다 나중에 들어온 주문이 먼저 배송되는 일은 없다" => "proved_within_bounds",
    "두 주문이 모두 배송된다" => "proved",
    "행동 ship_oldest 안의 단언은 언제나 통과한다" => "proved_within_bounds",
    "행동 cancel_latest 안의 단언은 언제나 통과한다" => "proved_within_bounds"
  }
}.freeze

SHOW_WITHOUT_CHECK = [
  %(    # 404 rather than 403, so that a stranger cannot tell which ids exist.\n    return head :not_found unless document.visible_to?(current_user)\n),
  ""
].freeze

# 일부러 심는 버그. 앱의 복사본에서 change의 앞쪽 글자를 뒤쪽으로 바꾼 뒤(정확히 한 군데여야 한다)
# 해당 증명을 돌리면, refutes에 적힌 성질이 재현된 반례와 함께 깨져야 한다.
# 그 반례는 Proven을 쓰지 않는 스크립트(verify/reenact)로 같은 앱에서 재현되어야 하고,
# 버그를 심지 않은 앱에서는 같은 걸음으로 깨지지 않아야 한다.
#   recipe: 반례의 걸음에 꼭 들어 있어야 하는 것(:job 은 '큐 작업이 나중에 실행되는 걸음')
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
  # 아래 둘은 큐 작업이 "나중에" 실행되는 순서를 탐색해야만 드러난다.
  {
    name: "취소된 주문에도 포인트를 적립함(작업이 주문 상태를 다시 확인하지 않음)",
    file: "app/jobs/award_points_job.rb",
    change: [%(      next unless order.paid? || order.shipped?\n), ""],
    proof: "order_proof.rb", reenact: "order.rb",
    refutes: "취소된 주문에는 적립 기록이 없다",
    recipe: [:job]
  },
  {
    name: "취소해도 적립한 포인트를 회수하지 않음",
    file: "app/models/order.rb",
    change: [%(      user.decrement!(:points, quantity) if points_awarded_at\n), ""],
    proof: "order_proof.rb", reenact: "order.rb",
    refutes: "포인트는 적립이 기록된 주문의 수량을 합친 것과 같다",
    recipe: [:job]
  },
  {
    name: "문서 보기에서 권한 검사를 빠뜨림",
    file: "app/controllers/documents_controller.rb",
    change: SHOW_WITHOUT_CHECK,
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
  },
  # 아래 둘은 로그인(쿠키)이 걸음에서 걸음으로 이어져야만 드러난다.
  {
    name: "문서 보기에서 권한 검사를 빠뜨림(로그인과 읽기가 다른 걸음)",
    file: "app/controllers/documents_controller.rb",
    change: SHOW_WITHOUT_CHECK,
    proof: "session_proof.rb", reenact: "session.rb",
    refutes: "행동 read 안의 단언은 언제나 통과한다",
    recipe: %w[log_in read]
  },
  {
    name: "로그아웃해도 세션이 남음",
    file: "app/controllers/sessions_controller.rb",
    change: [%(  def destroy\n    reset_session\n), %(  def destroy\n)],
    proof: "session_proof.rb", reenact: "session.rb",
    refutes: "로그인한 사람만 문서 목록을 받는다",
    recipe: %w[log_in log_out]
  },
  {
    name: "출금에서 잔액 검사를 빠뜨림",
    file: "app/services/withdraw.rb",
    change: [%(      raise Rejected, "insufficient funds" if account.balance < amount\n), ""],
    proof: "withdraw_proof.rb", reenact: "withdraw.rb",
    refutes: "행동 withdraw 안의 단언은 언제나 통과한다"
  },
  # 감사 기록은 다른 데이터베이스에 있다.
  {
    name: "출금의 감사 기록을 빠뜨림",
    file: "app/services/withdraw.rb",
    change: [%(    AuditEvent.create!(kind: "withdraw", account_id: account.id, amount: amount)\n), ""],
    proof: "withdraw_proof.rb", reenact: "withdraw.rb",
    refutes: "빠져나간 돈은 빠짐없이 감사 기록에 남는다"
  },
  # 메일은 상태가 아니다. 메일을 보내는 행동 안의 단언으로 잡는다.
  {
    name: "출금 알림 메일이 두 번 나감",
    file: "app/services/withdraw.rb",
    change: [
      %(    AccountMailer.withdrawal(account, amount).deliver_later\n),
      %(    AccountMailer.withdrawal(account, amount).deliver_later\n    AccountMailer.withdrawal(account, amount).deliver_later\n)
    ],
    proof: "withdraw_proof.rb", reenact: "withdraw.rb",
    refutes: "행동 withdraw 안의 단언은 언제나 통과한다"
  },
  {
    name: "쿠폰 한도 검사를 빠뜨림",
    file: "app/models/coupon.rb",
    change: [%(      raise NotRedeemable, "used up" if coupon.uses >= coupon.max_uses\n), ""],
    proof: "coupon_proof.rb", reenact: "coupon.rb",
    refutes: "행동 redeem 안의 단언은 언제나 통과한다"
  },
  # 시계가 흘러야(travel) 드러난다.
  {
    name: "기한이 지난 쿠폰을 받아 줌",
    file: "app/models/coupon.rb",
    change: [%(      raise NotRedeemable, "expired" if coupon.expires_at <= Time.current\n), ""],
    proof: "coupon_proof.rb", reenact: "coupon.rb",
    refutes: "행동 redeem 안의 단언은 언제나 통과한다",
    recipe: %w[next_day redeem]
  },
  # default_scope 에 가려진 행.
  {
    name: "지운 쿠폰을 받아 줌",
    file: "app/models/coupon.rb",
    change: ["coupon = lock.find_by(code: code)", "coupon = unscoped.lock.find_by(code: code)"],
    proof: "coupon_proof.rb", reenact: "coupon.rb",
    refutes: "행동 redeem 안의 단언은 언제나 통과한다",
    recipe: %w[soft_delete redeem]
  },
  # 아래는 모두 만든 시각으로 줄을 세운다. 증명은 시계를 보내지 않는다(travel 없음): 나중에 만든 주문이 더 나중
  # 시각을 갖는 것은 Proven의 시계가 읽을 때마다 흐르기 때문이다. 순서를 SQL로 고르든 Ruby에서 고르든 잡아야 한다.
  {
    name: "배송 순서가 거꾸로, Ruby에서 고름(max_by)",
    file: "app/models/order.rb",
    change: ["paid.order(:created_at).first&.ship!", "paid.max_by(&:created_at)&.ship!"],
    proof: "fulfillment_proof.rb", reenact: "fulfillment.rb",
    refutes: "행동 ship_oldest 안의 단언은 언제나 통과한다"
  },
  {
    name: "배송 순서가 거꾸로, SQL 집계로 고름(maximum)",
    file: "app/models/order.rb",
    change: ["paid.order(:created_at).first&.ship!", "paid.where(created_at: paid.maximum(:created_at)).first&.ship!"],
    proof: "fulfillment_proof.rb", reenact: "fulfillment.rb",
    refutes: "행동 ship_oldest 안의 단언은 언제나 통과한다"
  },
  {
    name: "배송 순서가 거꾸로, 열의 별칭으로 정렬",
    file: "app/models/order.rb",
    change: ["paid.order(:created_at).first&.ship!", %(paid.select("orders.*, orders.created_at AS placed").order("placed DESC").first&.ship!)],
    proof: "fulfillment_proof.rb", reenact: "fulfillment.rb",
    refutes: "행동 ship_oldest 안의 단언은 언제나 통과한다"
  },
  {
    name: "가장 오래된 주문을 취소함, Ruby에서 고름(min_by)",
    file: "app/models/order.rb",
    change: [".order(created_at: :desc).first&.cancel!", ".min_by(&:created_at)&.cancel!"],
    proof: "fulfillment_proof.rb", reenact: "fulfillment.rb",
    refutes: "행동 cancel_latest 안의 단언은 언제나 통과한다"
  },
  {
    name: "배송 순서가 거꾸로(가장 최근 주문이 먼저 나감)",
    file: "app/models/order.rb",
    change: ["paid.order(:created_at).first&.ship!", "paid.order(created_at: :desc).first&.ship!"],
    proof: "fulfillment_proof.rb", reenact: "fulfillment.rb",
    refutes: "행동 ship_oldest 안의 단언은 언제나 통과한다"
  },
  {
    name: "가장 오래된 주문을 취소함",
    file: "app/models/order.rb",
    change: [".order(created_at: :desc).first&.cancel!", ".order(:created_at).first&.cancel!"],
    proof: "fulfillment_proof.rb", reenact: "fulfillment.rb",
    refutes: "행동 cancel_latest 안의 단언은 언제나 통과한다"
  }
].freeze

# 설정이 다른 앱. 복사본의 설정을 바꾼 뒤에도 같은 판정이 나오고, 심은 버그도 그대로 잡아야 한다.
VARIANT_PROOFS = %w[DocumentAccessProof SessionProof WithdrawProof CouponProof].freeze
VARIANT_BUGS = [
  "문서 보기에서 권한 검사를 빠뜨림(로그인과 읽기가 다른 걸음)",
  "출금 알림 메일이 두 번 나감",
  "취소된 주문에도 포인트를 적립함(작업이 주문 상태를 다시 확인하지 않음)",
  "기한이 지난 쿠폰을 받아 줌"
].freeze
VARIANTS = [
  {
    name: "테스트를 실행기로 감싸지 않는 앱(executor_around_test_case = false)",
    file: "config/environments/test.rb",
    change: ["Rails.application.configure do\n", "Rails.application.configure do\n  config.active_support.executor_around_test_case = false\n"],
    proofs: VARIANT_PROOFS, planted: VARIANT_BUGS
  },
  {
    name: "CI처럼 모든 코드를 미리 읽어 두는 앱(CI=1, eager_load)",
    env: { "CI" => "1" },
    proofs: VARIANT_PROOFS, planted: VARIANT_BUGS
  }
].freeze

ADMIN_CHECK = "current_user&.admin?"
MEMO = [
  {
    file: "app/models/user.rb",
    change: [
      %(  validates :name, presence: true, uniqueness: true\n),
      %(  validates :name, presence: true, uniqueness: true\n\n  def self.admin_ids\n    @admin_ids ||= where(admin: true).ids\n  end\n)
    ]
  },
  { file: "app/controllers/application_controller.rb", change: [ADMIN_CHECK, "current_user && User.admin_ids.include?(current_user.id)"] }
].freeze
CURRENT_MEMO = [
  {
    file: "app/models/current.rb",
    change: [%(  attribute :user\n), %(  attribute :user\n\n  def admin?\n    @admin ||= user&.admin?\n  end\n)]
  },
  { file: "app/controllers/application_controller.rb", change: [ADMIN_CHECK, "Current.admin?"] }
].freeze
WITHOUT_EXECUTOR = VARIANTS.first.slice(:file, :change).freeze
SHIP_CLAIM = "행동 ship 안의 단언은 언제나 통과한다"
# 같은 앱 코드가 Rails 8.0에서는 버그고 8.1에서는 아니다. 8.0은 요청이 끝나면 Current의 값만 지우고
# 그 인스턴스는 스레드에 남겨 두어서(reset_all) 인스턴스 변수에 담은 메모가 다음 요청으로 샌다.
# 8.1은 인스턴스를 버린다(clear_all). 그래서 8.0에서는 반례(관리자가 다녀간 뒤의 요청)를 찾아야 하고, 8.1에서는 증명해야 한다.
CURRENT_LEAK = {
  hidden: "current_memo.rb", leaks_on: %w[8.0],
  exit: 1, verdicts: { SHIP_CLAIM => "refuted" }, says: "실제 실행에서 찾았습니다",
  reenact: "current_memo_trace.rb", refutes: SHIP_CLAIM,
  sound: { exit: 0, verdicts: { SHIP_CLAIM => "proved" } }
}.freeze
CACHED_ADMIN_CHECK = %(current_user && Rails.cache.fetch("admin_ids", expires_in: 5.minutes) { User.where(admin: true).ids }.include?(current_user.id))

# 함정: 데이터베이스에도 증명의 변수에도 없는 상태가 결과를 바꾸는 앱, 또는 그런 상태가 이어져야만 버그가 보이는 앱.
# 앱의 복사본에 changes(와 add 의 새 파일)를 넣고 verify/traps 의 증명을 돌린다.
# proved_ok 가 아닌 함정에서는 언제나-성질과 행동 안의 단언이 하나라도 "증명됨"으로 나오면 실패다.
#   hidden: Proven을 쓰지 않는 스크립트(verify/reenact). 그 앱에서 숨은 상태가 실제로 새는지 먼저 확인한다.
#   leaks_on: 새야 하는 Rails 줄. 새지 않는 줄에서는 sound 에 적힌 결과(증명됨)가 나와야 한다.
#   reenact, refutes: 그 성질의 반례가 나와야 하고, 그 걸음을 Proven 없이 밟아도 깨져야 한다(버그 없는 앱에서는 깨지지 않아야 한다).
# 탐색은 프로세스 하나에서 상태를 되돌려 가며 하므로 숨은 상태가 있으면 믿을 수 없다. 그때 Proven은 실제 실행을
# 하나씩 따로 해 보고, 거기서 깨지는 것을 찾으면 반례로 보고한다. 찾지 못하면 모름이다.
# 가장 오래된/최근 주문을 SQL의 ORDER BY 대신 Ruby에서 created_at을 비교해 고른다. 하는 일은 같다.
RUBY_SIDE_ORDER = [
  { file: "app/models/order.rb", change: ["paid.order(:created_at).first&.ship!", "paid.min_by(&:created_at)&.ship!"] },
  { file: "app/models/order.rb", change: [".order(created_at: :desc).first&.cancel!", ".max_by(&:created_at)&.cancel!"] }
].freeze

# Rails의 조건부 GET. ETag는 문서의 cache_key_with_version, 곧 고친 시각(마이크로초까지)에서 나온다.
CONDITIONAL_GET = [
  {
    file: "app/controllers/documents_controller.rb",
    change: [
      "    render json: document_json(document)\n  end\n\n  def update",
      "    render json: document_json(document) if stale?(document)\n  end\n\n  def update"
    ]
  }
].freeze

# 관리자의 id를 클래스가 읽힐 때 한 번 읽어 상수에 담아 둔다. 그 뒤에 관리자가 바뀌어도 상수는 그대로다.
BOOT_READ = [
  {
    file: "app/controllers/application_controller.rb",
    change: [
      "  before_action :set_current_user\n",
      "  before_action :set_current_user\n\n  ADMIN_IDS = User.where(admin: true).ids.freeze\n"
    ]
  },
  {
    file: "app/controllers/application_controller.rb",
    change: ["head :forbidden unless current_user&.admin?", "head :forbidden unless current_user && ADMIN_IDS.include?(current_user.id)"]
  }
].freeze

# 보낸 시각을 초 단위로만 적는 표.
NOTICES = {
  add: {
    "app/models/notice.rb" =>
      "# A notice sent to everybody. The newest one is shown first.\nclass Notice < ApplicationRecord\n" \
      "  def self.latest\n    order(:sent_at).last\n  end\nend\n"
  },
  changes: [
    {
      file: "db/schema.rb",
      change: [
        %(  create_table "orders", force: :cascade do |t|\n),
        %(  create_table "notices", force: :cascade do |t|\n    t.string "text", null: false\n) +
          %(    t.datetime "sent_at", precision: 0, null: false\n  end\n\n) +
          %(  create_table "orders", force: :cascade do |t|\n)
      ]
    }
  ],
  prepare: [%w[bin/rails db:schema:load]]
}.freeze

TRAPS = [
  {
    name: "클래스 수준 메모이제이션(관리자 목록)",
    changes: MEMO, proofs: ["memo_proof.rb"], exit: 1,
    hidden: "stale_admin.rb", leaks_on: %w[8.0 8.1],
    verdicts: { SHIP_CLAIM => "refuted" },
    says: "실제 실행에서 찾았습니다",
    reenact: "stale_admin_trace.rb", refutes: SHIP_CLAIM
  },
  {
    # 탐색도 재확인도 메모를 같은 값으로 채우고, 틀린 메모가 바꾸는 것은 응답 코드뿐인 세계.
    name: "클래스 수준 메모이제이션, 조용한 경우(DB는 같고 응답 코드만 다르다)",
    changes: MEMO, proofs: ["quiet_memo_proof.rb"], exit: 1,
    hidden: "stale_admin.rb", leaks_on: %w[8.0 8.1],
    verdicts: { SHIP_CLAIM => "refuted" },
    says: ["새 프로세스를 이 상태에서 시작했더니", "요청이 받은 응답이 달랐습니다", "실제 실행에서 찾았습니다"],
    reenact: "current_memo_trace.rb", refutes: SHIP_CLAIM
  },
  {
    name: "같은 앱, 관리자가 바뀌지 않는 두 세계: 앞 파일의 증명이 남긴 메모가 뒤 파일의 증명으로 넘어가지 않는다",
    changes: MEMO, proofs: ["contamination"], exit: 0, proved_ok: true,
    tally: { "proved" => 2 }
  },
  {
    name: "메모리 캐시(Rails.cache)",
    changes: [
      { file: "app/controllers/application_controller.rb", change: [ADMIN_CHECK, CACHED_ADMIN_CHECK] },
      { file: "config/environments/test.rb", change: ["config.cache_store = :null_store", "config.cache_store = :memory_store"] }
    ],
    proofs: ["cache_proof.rb"], exit: 1,
    hidden: "stale_admin.rb", leaks_on: %w[8.0 8.1],
    verdicts: { SHIP_CLAIM => "refuted" },
    says: "실제 실행에서 찾았습니다",
    reenact: "stale_admin_trace.rb", refutes: SHIP_CLAIM
  },
  {
    # 파일 캐시는 프로세스가 끝나도 남는다. 앞의 실행(여기서는 hidden 스크립트)이 남긴 관리자 목록 때문에
    # "buyer 가 배송 처리에 성공한다"가 처음부터 다시 실행해도 재현되지만, 캐시가 빈 실제 앱에서는 일어나지 않는 일이다.
    # 증명도 반례도 아니어야 한다.
    name: "파일 캐시(프로세스가 끝나도 남는 캐시): 증명도 반례도 아니다",
    changes: [
      { file: "app/controllers/application_controller.rb", change: [ADMIN_CHECK, CACHED_ADMIN_CHECK] },
      {
        file: "config/environments/test.rb",
        change: ["config.cache_store = :null_store", %(config.cache_store = :file_store, Rails.root.join("tmp/cache/admin").to_s)]
      }
    ],
    proofs: ["cache_proof.rb"], exit: 2,
    hidden: "stale_admin.rb", leaks_on: %w[8.0 8.1],
    verdicts: { SHIP_CLAIM => "unknown" },
    says: "프로세스가 끝나도 남아서"
  },
  {
    name: "Current 에 남는 메모이제이션",
    changes: CURRENT_MEMO, proofs: ["current_memo_proof.rb"], **CURRENT_LEAK
  },
  {
    name: "Current 에 남는 메모이제이션, 테스트를 실행기로 감싸지 않는 앱",
    changes: CURRENT_MEMO + [WITHOUT_EXECUTOR], proofs: ["current_memo_proof.rb"], **CURRENT_LEAK
  },
  {
    name: "데이터베이스가 채우는 시각(DEFAULT CURRENT_TIMESTAMP)",
    add: { "app/models/event.rb" => "# An audit trail row. The database stamps it.\nclass Event < ApplicationRecord\nend\n" },
    changes: [
      {
        file: "db/schema.rb",
        change: [
          %(  create_table "orders", force: :cascade do |t|\n),
          %(  create_table "events", force: :cascade do |t|\n    t.string "name", null: false\n) +
            %(    t.datetime "logged_at", default: -> { "CURRENT_TIMESTAMP" }, null: false\n  end\n\n) +
            %(  create_table "orders", force: :cascade do |t|\n)
        ]
      }
    ],
    prepare: [%w[bin/rails db:schema:load]],
    proofs: ["dbclock_proof.rb"], exit: 2,
    verdicts: { "기록된 시각이 지금보다 나중일 수는 없다" => "unknown" },
    says: "데이터베이스에게 지금 시각을 물었습니다"
  },
  {
    name: "큐 어댑터가 test 가 아닌 앱(inline): 작업이 그 자리에서 실행된다",
    changes: [
      {
        file: "config/environments/test.rb",
        change: ["Rails.application.configure do\n", "Rails.application.configure do\n  config.active_job.queue_adapter = :inline\n"]
      }
    ],
    proofs: ["test/proofs/order_proof.rb"], exit: 2,
    says: "InlineAdapter"
  },
  {
    # 심은 버그는 PLANTED 의 "취소된 주문에도 포인트를 적립함"과 같다. 작업이 나중에 실행되어야만 드러난다.
    name: "작업을 그 자리에서 실행하는 도우미(perform_enqueued_jobs)가 가린 작업 버그: 증명됐다고 하지 않는다",
    changes: [{ file: "app/jobs/award_points_job.rb", change: [%(      next unless order.paid? || order.shipped?\n), ""] }],
    proofs: ["drain_proof.rb"], exit: 2,
    verdicts: { "취소된 주문에는 적립 기록이 없다" => "unknown" },
    says: "그 자리에서 실행됐습니다"
  },
  # ---- 시각의 순서 ---------------------------------------------------------------------
  # 아래 올바른 앱들은 실제 앱에서(Proven 없이) 올바르게 동작하는지부터 확인하고(truth), 그 판정과 맞는지 본다.
  {
    name: "가장 오래된·최근 주문을 Ruby에서 고르는 올바른 앱(min_by/max_by): 시각이 같아져서 틀렸다고 하지 않는다",
    changes: RUBY_SIDE_ORDER, truth: ["ruby_order_truth.rb", false],
    proofs: ["ruby_order_proof.rb"], exit: 0, proved_ok: true,
    verdicts: {
      "기다리는 결제 주문보다 나중에 들어온 주문이 먼저 배송되는 일은 없다" => "proved_within_bounds",
      "행동 ship_oldest 안의 단언은 언제나 통과한다" => "proved_within_bounds",
      "행동 cancel_latest 안의 단언은 언제나 통과한다" => "proved_within_bounds"
    }
  },
  {
    # JSON의 시각은 밀리초까지, 데이터베이스의 시각은 마이크로초까지다. 초에 딱 떨어지는 시계에서는 둘이 같아 보인다.
    name: "밀리초까지만 보여 준 시각을 마이크로초까지 적힌 시각과 견주는 낙관적 잠금(정직한 고치기를 늘 거절한다)",
    changes: [
      {
        file: "app/controllers/documents_controller.rb",
        change: [
          "    return head :forbidden unless document.editable_by?(current_user)\n\n    document.update!(",
          "    return head :forbidden unless document.editable_by?(current_user)\n" \
          "    if params[:seen_updated_at].present? && document.updated_at != Time.iso8601(params[:seen_updated_at])\n" \
          "      return head :conflict\n    end\n\n    document.update!("
        ]
      },
      {
        file: "app/controllers/documents_controller.rb",
        change: ["confidential: document.confidential }", "confidential: document.confidential, updated_at: document.updated_at }"]
      }
    ],
    proofs: ["edit_proof.rb"], exit: 1,
    verdicts: { "행동 edit 안의 단언은 언제나 통과한다" => "refuted" },
    reenact: "edit_trace.rb", refutes: "행동 edit 안의 단언은 언제나 통과한다"
  },
  {
    name: "고친 적이 있는지를 시각으로 아는 올바른 앱(updated_at > created_at)",
    changes: [
      {
        file: "app/controllers/documents_controller.rb",
        change: ["confidential: document.confidential }", "confidential: document.confidential, edited: document.updated_at > document.created_at }"]
      }
    ],
    truth: ["edited_truth.rb", false],
    proofs: ["edited_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "행동 look 안의 단언은 언제나 통과한다" => "proved", "행동 rename 안의 단언은 언제나 통과한다" => "proved" }
  },
  {
    name: "조건부 GET(stale?)을 쓰는 올바른 앱: 고쳐도 고친 시각이 그대로라서 304를 준다고 하지 않는다",
    changes: CONDITIONAL_GET, truth: ["conditional_get_truth.rb", false],
    proofs: ["conditional_get_proof.rb"], exit: 0, proved_ok: true,
    verdicts: {
      "행동 fetch 안의 단언은 언제나 통과한다" => "proved_within_bounds",
      "행동 rename 안의 단언은 언제나 통과한다" => "proved_within_bounds",
      "브라우저가 304를 받는다" => "proved"
    }
  },
  {
    # ETag는 고친 시각에서 나온 값이라 고칠 때마다 전에 없던 값이 된다.
    name: "같은 앱, 고치는 횟수에 범위가 없는 증명: 닫히지 않는 세계에서 무엇이 계속 새 값을 갖는지 알려 준다",
    changes: CONDITIONAL_GET, proofs: ["conditional_get_endless_proof.rb"], options: ["--max-states", "150"], exit: 2,
    tally: { "unknown" => 2 }, says: ["상태마다 값이 가장 여러 가지였던 것", "증명의 변수 @etag", "bound로 범위를 정해"]
  },
  {
    name: "초 단위로 선언된 시각 열(datetime precision: 0)로 최근 것을 고르는 앱, 시계를 보내지 않는 증명: 증명도 반례도 아니다",
    **NOTICES, proofs: ["coarse_time_proof.rb"], exit: 2,
    verdicts: { "가장 최근 알림은 가장 나중에 보낸 알림이다" => "unknown" },
    says: ["마이크로초)까지 담지 못하게 선언", "travel 1.second"]
  },
  {
    name: "같은 앱, 알림을 보낼 때마다 시계를 1초 보내는 증명: 판정한다",
    **NOTICES, truth: ["coarse_truth.rb", false],
    proofs: ["coarse_travel_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "가장 최근 알림은 가장 나중에 보낸 알림이다" => "proved" }
  },
  # ---- 부팅할 때 읽은 데이터 -------------------------------------------------------------
  {
    # 테스트 환경이 클래스를 미리 다 읽으면(eager_load, 이 앱에서는 CI=1) 상수는 Proven이 테스트 DB를 비우기도 전에,
    # 거기 남아 있던 내용으로 채워진다. 어느 증명의 세계에도 없는 값이다.
    name: "클래스가 읽힐 때 관리자 목록을 상수에 담는 앱, 부팅하면서 클래스를 다 읽는 설정(CI=1): 부팅 중에 DB를 읽었다고 알리고 판정하지 않는다",
    changes: BOOT_READ, env: { "CI" => "1" }, truth: ["boot_read_truth.rb", true],
    proofs: ["boot_read_proof.rb"], exit: 2,
    verdicts: { "주문은 하나다" => "unknown" },
    says: ["앱이 부팅하는 동안", "app/controllers/application_controller.rb:7"]
  },
  {
    # 클래스는 첫 요청 때 읽힌다. 관리자가 한 번 요청한 뒤 물러나면 상수가 낡는다: 실제 실행을 하나씩 해 보다가 찾아낸다.
    name: "같은 앱, 클래스를 쓸 때 읽는 기본 설정: 낡은 상수 때문에 깨지는 실제 실행을 찾아낸다",
    changes: BOOT_READ, proofs: ["boot_read_proof.rb"], exit: 1,
    verdicts: { "행동 ship 안의 단언은 언제나 통과한다" => "refuted" },
    reenact: "boot_read_trace.rb", refutes: "행동 ship 안의 단언은 언제나 통과한다"
  },
  {
    # retry_on 은 기다리는 시간에 무작위 값을 더한다(retry_jitter, 새 앱의 기본 0.15). 다시 시도할 작업의 예약 시각이
    # 실행할 때마다 달라서 모든 경우를 봤다고 할 수 없다. 무엇이 달랐고 어떻게 하면 되는지를 알려 줘야 한다.
    name: "retry_on으로 다시 시도하는 작업, 기본 설정(무작위 지터): 모름이라 하고 달랐던 곳과 고칠 길을 알려 준다",
    proofs: ["retry_jitter_proof.rb"], exit: 2, verdicts: { "문서는 하나다" => "unknown" },
    says: ["큐에서 기다리는 작업 ProvenTrapPublishJob(Document#1)의 예약 시각(scheduled_at)", "retry_jitter = 0.15", "config.active_job.retry_jitter = 0"]
  },
  {
    name: "같은 앱, 알려 준 대로 테스트 환경에서 지터를 끔: 증명한다",
    changes: [{ file: "config/environments/test.rb", change: [%(  config.cache_store = :null_store\n), %(  config.cache_store = :null_store\n  config.active_job.retry_jitter = 0\n)] }],
    proofs: ["retry_jitter_proof.rb"], exit: 0, verdicts: { "문서는 하나다" => "proved" }, proved_ok: true
  },
  {
    name: "test/test_helper.rb의 class ActiveSupport::TestCase 안에 정의한 도우미를 증명에서 부름: 어디에 정의된 무엇인지와 쓰는 법을 알려 준다",
    changes: [{
      file: "test/test_helper.rb",
      change: [%(    # Add more helper methods to be used by all tests here...\n),
               %(    # Add more helper methods to be used by all tests here...\n    def make_user(name) = User.create!(name: name)\n)]
    }],
    proofs: ["helper_method_proof.rb"], exit: 2, verdicts: { "사용자는 하나다" => "unknown" },
    says: ["make_user은(는) test/test_helper.rb:14에 정의된 테스트 도우미입니다", "include 해서"]
  },
  {
    name: "만료되는 세션 쿠키(expire_after): 올바른 앱을 Proven 탓으로 모름이라고 하지 않는다",
    add: {
      "config/initializers/session_store.rb" =>
        %(Rails.application.config.session_store :cookie_store, key: "_shop_session", expire_after: 30.minutes\n)
    },
    proofs: ["timeout_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "행동 list 안의 단언은 언제나 통과한다" => "proved" }
  },
  {
    # 세션 id 는 Rails 가 무작위로 뽑는다. Proven 은 "어느 값이든 같은 것"으로 보고 상태를 합치는데,
    # 이 앱은 그 값을 표에 적어 두고 나중에 비교한다.
    name: "세션 id 를 표에 적어 두는 앱(신뢰한 브라우저)",
    add: {
      "app/controllers/devices_controller.rb" => <<~RUBY,
        # "Remember this browser": a signed-in user can mark the browser they are using as trusted.
        # The browser is recognised by its session id.
        class DevicesController < ApplicationController
          before_action :require_login

          def show
            render json: { trusted: TrustedDevice.exists?(user_id: current_user.id, token: session.id.to_s) }
          end

          def trust
            TrustedDevice.find_or_create_by!(user_id: current_user.id, token: session.id.to_s)
            head :no_content
          end
        end
      RUBY
      "app/models/trusted_device.rb" => "class TrustedDevice < ApplicationRecord\nend\n"
    },
    changes: [
      {
        file: "config/routes.rb",
        change: [
          %(  resource :session, only: %i[ create destroy ]\n),
          %(  resource :session, only: %i[ create destroy ]\n  resource :device, only: :show do\n    post :trust\n  end\n)
        ]
      },
      {
        file: "db/schema.rb",
        change: [
          %(  create_table "transfers", force: :cascade do |t|\n),
          %(  create_table "trusted_devices", force: :cascade do |t|\n    t.integer "user_id", null: false\n) +
            %(    t.string "token", null: false\n  end\n\n  create_table "transfers", force: :cascade do |t|\n)
        ]
      }
    ],
    prepare: [%w[bin/rails db:schema:load]],
    proofs: ["device_proof.rb"], exit: 1,
    hidden: "device.rb", leaks_on: %w[8.0 8.1],
    verdicts: { "행동 look 안의 단언은 언제나 통과한다" => "refuted", "행동 log_in 안의 단언은 언제나 통과한다" => "unknown" },
    says: ["세션 id·CSRF 토큰만 새로 뽑은 것으로 바꿔서", "실제 실행에서 찾았습니다", "새로 뽑혔습니다"],
    reenact: "device_trace.rb", refutes: "행동 look 안의 단언은 언제나 통과한다", only_here: true
  },
  {
    # 앱이 띄운 스레드는 블록이 끝난 뒤에도 일한다. 얼마나 걸리든(LOYALTY_DELAY) 판정하지 않고, 멈춰 서지도 않는다.
    name: "결제 뒤의 일을 스레드에서 하는 앱(Thread.new)",
    changes: [
      {
        file: "app/models/order.rb",
        change: [
          %(    AwardPointsJob.perform_later(self)\n),
          %(    Thread.new do\n      sleep 0.05 # the loyalty service\n      user.increment!(:points, quantity)\n) +
            %(      update!(points_awarded_at: Time.current)\n    end\n)
        ]
      }
    ],
    proofs: ["thread_proof.rb"], exit: 2,
    verdicts: { "취소된 주문은 포인트를 남기지 않는다" => "unknown" },
    says: ["다른 스레드에서 일을 했습니다", "app/models/order.rb"]
  },
  {
    name: "setup 에서 로그인해 둔 브라우저: 권한 검사가 빠진 앱의 버그가 행동에서 보인다",
    changes: [{ file: "app/controllers/documents_controller.rb", change: SHOW_WITHOUT_CHECK }],
    proofs: ["login_in_setup_proof.rb"], exit: 1, proved_ok: true,
    verdicts: { "행동 read 안의 단언은 언제나 통과한다" => "refuted" },
    reenact: "login_in_setup.rb", refutes: "행동 read 안의 단언은 언제나 통과한다"
  }
].freeze

# 정직함 시나리오. 올바른 앱을 상대로 일부러 곤란한 증명(verify/scenarios)을 돌린다.
# 핵심은 "증명됨"이 나오면 안 되는 곳에서 나오지 않는 것, 그리고 어떤 경우에도 테스트 DB가 그대로인 것.
#   exit: 종료 코드  verdicts: 성질 → 판정  tally: 판정별 개수  says: 보고서에 들어 있어야 하는 말
#   states: 탐색한 상태 수  options: proven 에 줄 옵션  env: 환경 변수
unknown = ->(*descriptions) { descriptions.to_h { |description| [description, "unknown"] } }
SCENARIOS = [
  # ---- 끝까지 보지 못한 세계 ------------------------------------------------------------
  {
    file: "endless_proof.rb", exit: 2,
    why: "끝없이 늘어나는 세계는 한도에서 멈추고 모름이라고 한다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "한도에 닿았습니다"
  },
  {
    file: "deep_bug_proof.rb", exit: 2, options: ["--max-states", "4"],
    why: "한도보다 깊은 곳의 버그: 거기까지 못 갔으면 증명됨이 아니라 모름이다",
    verdicts: unknown.("카운터는 6보다 작다")
  },
  {
    file: "deep_bug_proof.rb", exit: 1,
    why: "같은 버그: 한도가 넉넉하면 반례로 잡는다",
    verdicts: { "카운터는 6보다 작다" => "refuted" }
  },
  {
    file: "depth_message_proof.rb", exit: 2,
    why: "한도에 닿았을 때 '몇 걸음까지 봤는지'는 범위 안의 실행에 대해서만 말한다",
    verdicts: unknown.("잔액은 100 미만이다", "잔액이 40이 된다"), says: "범위 안의 8걸음 이하"
  },
  {
    file: "loop_proof.rb", exit: 2,
    why: "끝나지 않는 블록은 시간 한도에서 끊고 모름이라고 한다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "끝나지 않아 중단했습니다"
  },
  {
    file: "audit_time_proof.rb", exit: 2,
    why: "세계가 닫혔어도 재확인을 시간 안에 끝내지 못하면 증명됐다고 하지 않는다",
    verdicts: unknown.("계좌가 있다"), says: "재확인"
  },
  {
    file: "empty_world_proof.rb", exit: 2,
    why: "범위가 시작 상태부터 배제하면(확인할 세계가 없으면) 증명됐다고 하지 않는다",
    verdicts: unknown.("아무 계좌도 없다"), says: "확인할 세계가 없습니다"
  },
  {
    file: "still_world_proof.rb", exit: 0,
    why: "아무것도 움직이지 않는 세계에서는 증명됨이 시작 상태 하나에 대한 말임을 알린다",
    verdicts: { "잔액은 음수가 되지 않는다" => "proved" }, says: "한 발짝도 움직이지 않았습니다"
  },
  {
    file: "impossible_proof.rb", exit: 1,
    why: "일어날 수 있다고 적었지만 닫힌 세계 어디에서도 일어나지 않으면 거짓이라고 한다",
    verdicts: { "잔액이 100이 된다" => "refuted", "잔액은 음수가 되지 않는다" => "proved" }
  },
  {
    file: "no_property_proof.rb", exit: 2,
    why: "확인할 성질이 하나도 없는 증명은 통과로 치지 않는다",
    tally: {}, says: "확인할 성질이 하나도 없습니다"
  },

  # ---- 데이터베이스 밖에 숨은 상태, 실행할 때마다 달라지는 것 ---------------------------------
  {
    file: "hidden_state_proof.rb", exit: 2,
    why: "DB 밖에 숨은 상태에 따라 결과가 달라지면, 닫혀도 증명됐다고 하지 않는다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "다시 실행했더니 결과가 달랐습니다"
  },
  {
    file: "mismatch_proof.rb", exit: 2,
    why: "전역 변수에 따라 결과가 달라지는 행동은 재확인에서 드러난다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "다시 실행했더니 결과가 달랐습니다"
  },
  {
    file: "vanishing_proof.rb", exit: 1,
    why: "탐색에서 나온 두 걸음짜리는 새 프로세스에서 재현되지 않는다. 대신 실제 실행을 따로 해 보고, 정말로 깨지는 세 걸음짜리를 찾아 보고한다",
    verdicts: { "잔액은 음수가 되지 않는다" => "refuted" }, says: "실제 실행에서 찾았습니다"
  },
  {
    file: "vanishing_for_good_proof.rb", exit: 2,
    why: "탐색하는 프로세스에 쌓인 것 때문에만 나타나고 어떤 실제 실행에서도 나오지 않는 것은 반례로 보고하지 않는다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "이 성질이 깨지는 실행은 찾지 못했습니다"
  },
  {
    file: "global_setup_proof.rb", exit: 2,
    why: "setup이 프로세스에 남기는 설정(전역 변수)에 기대는 세계는 새 프로세스의 재확인에서 드러난다",
    verdicts: unknown.("잔액은 2 이하다"), says: "다시 실행했더니 결과가 달랐습니다"
  },
  {
    file: "global_toplevel_proof.rb", exit: 0,
    why: "같은 설정을 증명 파일의 맨 위에서 정하면(모든 프로세스에 똑같이 있으므로) 증명된다",
    verdicts: { "잔액은 2 이하다" => "proved", "잔액이 2가 된다" => "proved" }
  },
  {
    file: "random_proof.rb", exit: 2,
    why: "무작위 값에 기대는 행동은 모름이라고 한다",
    verdicts: unknown.("잔액은 음수가 되지 않는다")
  },
  {
    file: "random_setup_proof.rb", exit: 2,
    why: "실행할 때마다 달라지는 setup은 모름이라고 한다",
    verdicts: unknown.("사용자가 있다"), says: "달랐던 곳: users#1의 name"
  },
  {
    file: "random_check_proof.rb", exit: 2,
    why: "실행할 때마다 답이 달라지는 확인 블록은 재확인에서 드러난다",
    verdicts: unknown.("늘 참은 아닌 것"), says: "답이 달랐습니다"
  },
  {
    file: "flaky_bound_proof.rb", exit: 2,
    why: "답이 실행할 때마다 달라지는 범위 블록으로는 아무것도 증명하지 않는다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "답이 달랐습니다"
  },
  {
    file: "time_ties_proof.rb", exit: 0,
    why: "시계를 보내지 않아도 나중에 만든 행이 더 나중 시각을 갖는다: 시각으로 줄을 세우는 올바른 앱이 증명된다",
    verdicts: {
      "만든 시각은 만든 순서대로다" => "proved_within_bounds", "두 주문이 모두 배송된다" => "proved",
      "행동 ship_oldest 안의 단언은 언제나 통과한다" => "proved_within_bounds",
      "행동 cancel_latest 안의 단언은 언제나 통과한다" => "proved_within_bounds"
    },
    says: "시각의 앞뒤 순서만 다른 상태를 하나로 치면"
  },
  {
    file: "sql_clock_proof.rb", exit: 2,
    why: "SQL이 CURRENT_TIMESTAMP를 쓰면(멈춘 시계를 따르지 않으므로) 모름이라고 한다",
    tally: { "unknown" => 2 }, says: "데이터베이스에게 지금 시각을 물었습니다"
  },
  {
    file: "insert_all_proof.rb", exit: 2,
    why: "insert_all이 DB의 시계로 시각을 채우면 모름이라고 한다",
    verdicts: unknown.("사용자는 세 명을 넘지 않는다"), says: "데이터베이스에게 지금 시각을 물었습니다"
  },
  {
    file: "mail_in_check_proof.rb", exit: 2,
    why: "보낸 메일은 상태가 아니다: 확인 블록이 메일 목록을 읽으면(언제나 비어 있어 공허하게 참이 되므로) 모름이라고 한다",
    verdicts: unknown.("알림 메일은 출금 횟수보다 많지 않다"), says: "보낸 메일"
  },
  {
    file: "mail_action_proof.rb", exit: 2,
    why: "deliver_later 메일을 assert_emails로 확인하면(배달 작업을 그 자리에서 실행하므로) 모름이라고 하고, assert_enqueued_emails를 권한다",
    verdicts: unknown.("잔액은 음수가 되지 않는다", "행동 withdraw 안의 단언은 언제나 통과한다"), says: "assert_enqueued_emails"
  },
  {
    file: "mail_now_proof.rb", exit: 0,
    why: "그 자리에서 보내는 메일(deliver_now)은 보내는 행동 안에서 assert_emails로 확인한다",
    verdicts: { "알림은 두 번을 넘지 않는다" => "proved", "행동 remind 안의 단언은 언제나 통과한다" => "proved" }
  },
  {
    file: "job_performed_proof.rb", exit: 2,
    why: "행동이 작업을 그 자리에서 실행해 버리면(perform_enqueued_jobs, assert_performed_jobs) 나중에 실행되는 경우를 보지 못했으므로 모름이라고 한다",
    tally: { "unknown" => 5 }, says: "그 자리에서 실행됐습니다"
  },
  {
    file: "job_cleared_proof.rb", exit: 2,
    why: "행동이 큐를 비우면(clear_enqueued_jobs) 지워진 작업이 하는 일을 보지 못했으므로 모름이라고 한다",
    verdicts: unknown.("취소된 주문에는 적립 기록이 없다"), says: "작업을 지웠습니다"
  },
  {
    file: "sql_clock_subsec_proof.rb", exit: 2,
    why: "SQL이 'subsec'이나 값으로 받은 'now'로 DB의 시계를 읽어도 모름이라고 한다",
    tally: { "unknown" => 2 }, says: "데이터베이스에게 지금 시각을 물었습니다"
  },
  {
    file: "thread_joined_proof.rb", exit: 2,
    why: "행동이 띄운 스레드는, 블록 안에서 끝나더라도(join) 따라갈 수 없는 것으로 본다",
    verdicts: unknown.("사용자는 한 명이다"), says: ["다른 스레드에서 일을 했습니다", "thread_joined_proof.rb:7"]
  },
  {
    file: "hash_default_proof.rb", exit: 2,
    why: "기본값이 있는 Hash는 다음 블록에서 다르게 답하므로, 말없이 기본값을 버리지 않는다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "기본값이 있는 Hash"
  },
  {
    file: "reserved_selected_proof.rb", exit: 2,
    why: "Rails 테스트 도우미가 잠깐 쓰는 이름(@selected, @routes)에 증명이 담은 값도 말없이 잃어버리지 않는다",
    tally: { "unknown" => 2 }, says: ["@selected", "@routes"]
  },
  {
    file: "block_assertion_raise_proof.rb", exit: 2,
    why: "assert_difference 블록 안에서 난 예외를 엉뚱한 NameError(tagged_logger)가 아니라 그 예외로 보고한다",
    tally: { "unknown" => 2 }, says: "ActiveRecord::RecordInvalid: Validation failed"
  },
  {
    file: "untracked_tables_proof.rb", exit: 2,
    why: "상태로 다루지 않는 표(ar_internal_metadata, SQLite 통계)에 쓰는 세계는 판정하지 않고, 그 표들도 실행 전으로 되돌린다",
    tally: { "unknown" => 2 }, says: ["표(ar_internal_metadata)", "스키마가 바뀌었습니다"]
  },
  {
    file: "second_browser_proof.rb", exit: 2,
    why: "open_session으로 연 두 번째 브라우저를 다음 블록으로 넘기려 하면 무엇이 안 되는지 알려 준다",
    verdicts: unknown.("사용자가 있다"), says: "두 번째 브라우저"
  },
  {
    file: "current_setup_proof.rb", exit: 2,
    why: "setup이 Current에 넣어 둔 값은 행동에서 보이지 않는다: 말없이 넘어가지 않고 알린다",
    tally: {}, says: "Current.user"
  },

  # ---- 걸음에서 걸음으로 이어지는 것 -------------------------------------------------------
  {
    file: "ivar_carry_proof.rb", exit: 0,
    why: "행동이 바꾼 인스턴스 변수는 다음 블록으로 이어지고, 상태의 일부다",
    verdicts: { "잔액은 입금한 횟수와 같다" => "proved_within_bounds", "세 번 입금한다" => "proved" }, says: "@deposits: 2 → 3"
  },
  {
    file: "ivar_leak_proof.rb", exit: 0,
    why: "인자 값을 고친 것과 저장하지 않은 레코드 변경은 다른 실행으로 새지 않는다",
    tally: { "proved" => 4 }, states: 1
  },
  {
    file: "ivar_in_check_proof.rb", exit: 2,
    why: "확인 블록이 인스턴스 변수를 바꾸면 모름이라고 한다",
    verdicts: unknown.("잔액은 양수다"), says: "인스턴스 변수 @seen"
  },
  {
    file: "gone_record_proof.rb", exit: 0,
    why: "변수가 가리키던 레코드가 지워지면 그 변수는 다음 블록에서 nil이다",
    verdicts: { "토큰이 지워지면 변수도 비어 있다" => "proved", "토큰이 지워진다" => "proved" }
  },
  {
    file: "reserved_ivar_proof.rb", exit: 2,
    why: "Rails 테스트 도우미가 쓰는 이름(@request)의 변수는 말없이 잃어버리지 않는다",
    verdicts: unknown.("주문은 pending이 아니다"), says: "@request"
  },
  {
    file: "host_setup_proof.rb", exit: 0,
    why: "setup에서 정한 브라우저 설정(host!, https!, 쿠키)은 행동과 확인으로 이어진다",
    verdicts: { "요청은 admin.example.com 으로 간다" => "proved", "행동 probe 안의 단언은 언제나 통과한다" => "proved" }
  },
  {
    file: "zone_proof.rb", exit: 0,
    why: "행동이 바꾼 시간대(Time.zone)는 다음 블록으로 이어진다",
    verdicts: { "시간대는 UTC 아니면 서울이다" => "proved", "서울 시간대에서 기록한다" => "proved" }, says: "Seoul"
  },

  # ---- 행동이 끝까지 가지 못한 경우 --------------------------------------------------------
  {
    file: "raising_action_proof.rb", exit: 2,
    why: "행동이 예상 못 한 예외로 끝나면 증명됐다고 하지 않는다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "예외로 끝난 행동"
  },
  {
    file: "aborted_proof.rb", exit: 1,
    why: "행동 안의 단언이 실패하면 그 실행은 거기서 끊긴다: 반쯤 진행된 상태를 다른 성질의 반례로 삼지 않는다",
    verdicts: { "행동 move_one 안의 단언은 언제나 통과한다" => "refuted", "돈은 보존된다" => "unknown" }
  },
  {
    file: "aborted_raise_proof.rb", exit: 2,
    why: "행동이 중간에 예외로 끝나면 반쯤 진행된 상태를 성질의 반례로 삼지 않고 모름이라고 한다",
    verdicts: unknown.("돈은 보존된다"), says: "예외로 끝난 행동"
  },
  {
    file: "keep_going_proof.rb", exit: 1,
    why: "행동의 단언이 실패하면, 그 뒤에 이어졌을 일을 확인하지 못한 성질은 모름이다",
    verdicts: { "행동 overdraw 안의 단언은 언제나 통과한다" => "refuted", "잔액은 음수가 되지 않는다" => "unknown" }
  },
  {
    file: "keep_going_proof.rb", exit: 1, options: ["--keep-going"],
    why: "--keep-going으로 세계가 닫혀도 마찬가지다: 단언 실패로 끊긴 실행이 있으면 증명됨이 아니다",
    verdicts: { "행동 overdraw 안의 단언은 언제나 통과한다" => "refuted", "잔액은 음수가 되지 않는다" => "unknown" },
    says: "단언이 실패한 실행은 거기서 끊기므로"
  },
  {
    file: "keep_going_sometimes_proof.rb", exit: 1, options: ["--keep-going"],
    why: "단언 실패로 끊긴 실행이 있으면 '일어날 수 없다'고도 말하지 않는다",
    verdicts: { "행동 drain 안의 단언은 언제나 통과한다" => "refuted", "잔액이 0이 된다" => "unknown" }
  },
  {
    file: "witness_problem_proof.rb", exit: 2,
    why: "예외로 끝난 행동이 있으면 '일어날 수 있다'의 증거를 찾지 못해도 거짓이라고 하지 않는다",
    verdicts: unknown.("잔액이 0으로 남는다")
  },
  {
    file: "swallowed_assert_proof.rb", exit: 1, options: ["--keep-going"],
    why: "앱이 삼킨 단언 실패(rescue Exception)와 다른 스레드에서 난 단언 실패도 놓치지 않는다",
    verdicts: { "행동 rescued 안의 단언은 언제나 통과한다" => "refuted", "행동 threaded 안의 단언은 언제나 통과한다" => "refuted" }
  },
  {
    file: "exit_action_proof.rb", exit: 2,
    why: "행동이 exit을 불러도 실행이 끝나지 않고, 그 행동을 문제로 알린다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "SystemExit"
  },
  {
    file: "exit_bang_proof.rb", exit: 3,
    why: "행동이 프로세스를 그 자리에서 끝내면(exit!) 판정 없이 끝났다고 알린다",
    says: "결과를 돌려주지 않고 끝났습니다"
  },
  {
    file: "first_refuted_proof.rb", exit: 1,
    why: "앞 증명에서 반례가 나와도 뒤 증명을 실행한다",
    verdicts: { "사용자가 없다" => "refuted", "사용자가 있다" => "unknown" }
  },
  {
    file: "notimpl_proof.rb", exit: 2,
    why: "NotImplementedError(StandardError가 아닌 예외)로 끝난 행동도 문제로 알린다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "NotImplementedError"
  },
  {
    file: "skip_proof.rb", exit: 2,
    why: "행동 안의 skip은 반례도 통과도 아니다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "skip을 쓸 수 없습니다"
  },
  {
    file: "bad_utf8_proof.rb", exit: 2,
    why: "DB에 넣을 수 없는 바이트를 쓰려다 예외로 끝난 행동을 알린다",
    verdicts: unknown.("본문이 바뀐다"), says: "예외로 끝난 행동"
  },
  {
    file: "open_transaction_proof.rb", exit: 2,
    why: "행동이 트랜잭션을 연 채로 끝나면 모름이라고 한다",
    verdicts: unknown.("토큰은 하나다"), says: "트랜잭션을 연 채로"
  },
  {
    file: "open_tx_proof.rb", exit: 2,
    why: "첫 행동이 트랜잭션을 연 채로 끝나도 마찬가지다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "트랜잭션을 연 채로"
  },
  *%w[break return throw stack].map do |jump|
    {
      file: "jumps_proof.rb", exit: 2, env: { "JUMP" => jump },
      why: "행동 블록이 #{jump}(으)로 빠져나가도 실행이 끝나지 않고 문제로 알린다",
      verdicts: unknown.("계좌가 있다")
    }
  end,

  # ---- 범위 -----------------------------------------------------------------------------
  {
    file: "cut_count_proof.rb", exit: 0,
    why: "범위 밖으로 나간 실행이 몇 번인지 알린다",
    # (상태는 여섯: 잔액 0~4와, 다른 값이었다가 0으로 돌아온 상태. 뒤의 것은 고친 시각이 만든 시각보다 나중이다.)
    verdicts: { "계좌가 있다" => "proved_within_bounds" }, says: "범위 밖으로 나간 실행 30번"
  },
  {
    file: "cut_assert_proof.rb", exit: 1,
    why: "범위 밖 상태로 끝나는 실행이어도, 행동 안의 단언 실패는 반례다",
    verdicts: { "행동 sign_up 안의 단언은 언제나 통과한다" => "refuted" }
  },
  {
    file: "cut_assertion_proof.rb", exit: 1,
    why: "범위 안의 상태에서 시작해 범위 밖으로 나가는 실행의 단언 실패를 잡는다",
    verdicts: { "행동 transfer 안의 단언은 언제나 통과한다" => "refuted" }
  },
  {
    file: "cut_raise_proof.rb", exit: 2,
    why: "범위 밖으로 나가는 실행이 예외로 끝나도 숨기지 않는다",
    verdicts: unknown.("사용자가 있다"), says: "예외로 끝난 행동"
  },
  {
    file: "bound_clock_proof.rb", exit: 2,
    why: "범위 블록이 시계를 움직이면 그 범위로는 아무것도 증명하지 않는다",
    verdicts: unknown.("오늘은 1월 1일이 아니다"), says: "시계를 움직였습니다"
  },

  # ---- 확인 블록 -------------------------------------------------------------------------
  {
    file: "writing_check_proof.rb", exit: 2,
    why: "확인 블록이 DB에 쓰려 하면 막고 모름이라고 한다",
    verdicts: unknown.("계좌가 있다"), says: "읽기만 해야"
  },
  {
    file: "swallowed_write_proof.rb", exit: 2,
    why: "확인 블록이 쓰기를 시도하고 그 예외를 삼켜도 드러난다",
    tally: { "unknown" => 2 }, says: "데이터베이스에 쓰려고 했습니다"
  },
  {
    file: "broken_check_proof.rb", exit: 2,
    why: "확인 블록이 예외를 내면 참도 거짓도 아닌 모름이다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "확인 블록이 예외로 끝났습니다"
  },
  {
    file: "nil_check_proof.rb", exit: 2,
    why: "단언만 있고 참/거짓을 돌려주지 않는 확인 블록은 참으로 치지 않는다",
    tally: { "unknown" => 2 }, says: "true나 false가 아닌 것(nil)"
  },
  {
    file: "truthy_proof.rb", exit: 2,
    why: "true/false가 아닌 값을 돌려주는 확인 블록은 참으로 치지 않는다",
    tally: { "unknown" => 3 }, says: "true나 false가 아닌 것"
  },
  {
    file: "skip_check_proof.rb", exit: 2,
    why: "확인 블록의 skip은 통과가 아니다",
    verdicts: unknown.("주문 수량은 1 이상이다"), says: "skip을 쓸 수 없습니다"
  },
  {
    file: "job_in_check_proof.rb", exit: 2,
    why: "확인 블록이 작업을 큐에 넣으면 모름이라고 한다",
    verdicts: unknown.("사용자가 있다"), says: "작업을 큐에 넣었습니다"
  },
  {
    file: "clock_in_check_proof.rb", exit: 2,
    why: "확인 블록이 시계를 움직이면 모름이라고 한다",
    verdicts: unknown.("사용자가 있다"), says: "시계를 움직였습니다"
  },
  {
    file: "travel_check_proof.rb", exit: 1,
    why: "확인 블록이 블록 없이 travel하면 그 확인만 모름이고, 다른 확인은 영향받지 않는다",
    verdicts: { "한 달 뒤에도 계좌는 있다" => "unknown", "지금은 2월이다" => "refuted", "지금은 1월이다" => "proved" }
  },
  {
    file: "travel_block_check_proof.rb", exit: 0,
    why: "확인 블록 안에서 블록을 준 travel_to는(끝나면 시계가 돌아오므로) 쓸 수 있다",
    verdicts: { "이틀 뒤에도 잔액의 합은 7이다" => "proved", "지금은 실행을 시작한 그 시각이다" => "proved" }
  },
  {
    file: "travel_block_true_proof.rb", exit: 0,
    why: "확인 블록의 값이 travel_to 블록의 값이어도 그대로 판정한다",
    verdicts: { "1년 뒤에도 계좌는 있다" => "proved" }
  },
  *%w[check_return check_break].map do |jump|
    {
      file: "jumps_proof.rb", exit: 2, env: { "JUMP" => jump },
      why: "확인 블록이 #{jump.delete_prefix("check_")}(으)로 빠져나가면 그 확인은 모름이다",
      tally: { "unknown" => 1, "proved" => 1 }, says: "확인 블록이 예외로 끝났습니다"
    }
  end,

  # ---- 시계 -----------------------------------------------------------------------------
  {
    file: "ticking_clock_proof.rb", exit: 0,
    why: "시계는 읽을 때마다 흐른다: 기록된 시각은 서로 다르고 순서대로이며, 그래도 세계는 닫힌다",
    verdicts: {
      "기록된 시각은 지금보다 앞이다" => "proved", "같은 시각이 두 번 기록되지 않는다" => "proved",
      "주문을 고친 시각은 만든 시각보다 뒤다" => "proved", "시계는 같은 초 안에 있다" => "proved",
      "먼저 만든 주문이 나중에 배송된다" => "proved", "먼저 만든 주문이 먼저 배송된다" => "proved"
    }
  },
  {
    file: "fractional_clock_proof.rb", exit: 0,
    why: "1초보다 잘게 보낸 시계: with_usec를 주면 그 시각을 지난 때로 가고, 안 주면 Rails 테스트처럼 초 아래를 버린다",
    verdicts: {
      "시계는 문서에 적힌 횟수만큼 0.25초 이상 흘렀다" => "proved", "흐른 시간은 횟수만큼의 초를 넘지 않는다" => "proved",
      "0.75초 넘게 흐른다" => "proved", "행동 truncated 안의 단언은 언제나 통과한다" => "proved"
    }
  },
  {
    file: "freeze_time_proof.rb", exit: 2,
    why: "freeze_time은 받아 주지 않고 까닭과 대신 쓸 것을 알려 준다(멈춘 시계에서는 나중에 쓴 행이 먼저 쓴 행과 같은 시각을 갖는다)",
    verdicts: unknown.("계좌가 있다"), says: ["freeze_time은 쓸 수 없습니다", "변수에 담아 쓰고"]
  },
  {
    file: "pace_walk_proof.rb", exit: 2,
    why: "한 걸음이 몇 마이크로초 만에 끝나는 시계에서만 참인 성질: 시각들을 멀리 떨어뜨려 같은 상태까지 다시 걸어가 보고, 증명됐다고 하지 않는다",
    verdicts: unknown.("고친 시각과 만든 시각은 같은 밀리초에 있다"), says: ["다시 걸어왔더니", "두 시각 사이의 거리"]
  },
  {
    file: "pace_counterexample_proof.rb", exit: 2,
    why: "한 걸음이 몇 마이크로초 만에 끝나는 시계에서만 깨지는 성질: 타이밍에 달린 일을 반례라고 하지 않는다",
    verdicts: unknown.("고친 문서의 고친 시각은 만든 시각과 다른 밀리초에 있다"),
    says: ["얼마나 빨리 이어지느냐에 따라", "반례로 삼지 않습니다"]
  },
  {
    file: "early_rerun_proof.rb", exit: 2, options: ["--max-states", "150"],
    why: "실행할 때마다 다른 값을 적는 행동: 한도에 닿을 때까지 기다리게 하지 않고, 첫 실행을 그 자리에서 한 번 더 해 보고 곧바로 알린다",
    verdicts: unknown.("문서는 하나다"),
    says: ["상태 2개, 실행 1번", "같은 상태에서 같은 걸음을 다시 실행했더니 결과가 달랐습니다: measure(document: Document#1)", "달랐던 곳: documents#1의 body"]
  },
  {
    file: "no_request_proof.rb", exit: 2,
    why: "앞 행동이 보낸 요청의 응답을 다음 행동에서 단언함(Rails 테스트의 습관): 응답은 이어지지 않는다는 것과 고칠 길을 알려 준다",
    verdicts: unknown.("사용자는 하나다"),
    says: ["assert_response (", "no_request_proof.rb:11", "이 블록에서는 아직 요청을 보내지 않았습니다", "한 블록 안에 함께 적으세요"]
  },
  {
    file: "follow_redirect_proof.rb", exit: 2,
    why: "앞 행동이 보낸 요청의 리다이렉트를 다음 행동에서 따라가려 함: 'not a redirect!' 대신 까닭을 알려 준다",
    verdicts: unknown.("사용자는 하나다"), says: ["follow_redirect! (", "이 블록에서는 아직 요청을 보내지 않았습니다"]
  },
  {
    file: "response_across_proof.rb", exit: 2,
    why: "앞 걸음의 응답을 확인 블록에서 읽음: nil에 대한 NoMethodError에 까닭과 고칠 길을 덧붙인다",
    verdicts: unknown.("마지막 응답은 성공이다"), says: ["response가 nil입니다", "요청을 보내는 행동 안에 적으세요"]
  },
  {
    file: "test_helper_method_proof.rb", exit: 2,
    why: "class ActiveSupport::TestCase 안에 정의한 도우미를 증명에서 부름: 어디에 정의됐는지와 모듈로 옮기라는 안내를 덧붙인다",
    verdicts: unknown.("사용자가 있다"), says: ["test_helper_method_proof.rb:4에 정의된 테스트 도우미입니다", "모듈로 옮겨서"]
  },
  {
    file: "stride_proof.rb", exit: 2,
    why: "앱이 두 시각 사이의 거리(마이크로초)에 기대면, 시계가 흐르는 폭을 바꿔 다시 실행해서 알아채고 모름이라고 한다",
    verdicts: unknown.("문서가 있다"), says: "두 시각 사이의 거리"
  },
  {
    file: "due_fraction_proof.rb", exit: 0,
    why: "예약 시각에 초 아래 자리가 있는 작업도 예약 시각보다 먼저 실행하지 않는다",
    verdicts: {
      "작업은 예약 시각보다 먼저 실행되지 않는다" => "proved", "작업이 실행된다" => "proved",
      "작업이 실행된 때는 예약 시각에서 1초를 넘기지 않았다" => "proved"
    }
  },
  {
    file: "travel_block_proof.rb", exit: 1,
    why: "행동의 travel_to 블록 안에서 실패한 단언을 잡는다",
    verdicts: { "행동 next_day 안의 단언은 언제나 통과한다" => "refuted" }
  },
  {
    file: "travel_block_bound_proof.rb", exit: 1,
    why: "행동이 travel_to/travel 블록 안에서 바꾼 것도 본다",
    verdicts: { "잔액은 음수가 되지 않는다" => "refuted" }
  },
  {
    file: "wait_trace_proof.rb", exit: 1,
    why: "시계만 흐른 걸음도 반례의 경로에 보인다",
    verdicts: { "아직 1월이다" => "refuted" }, says: "시계가"
  },

  # ---- 큐 작업 ---------------------------------------------------------------------------
  {
    file: "jobs_proof.rb", exit: 0,
    why: "큐에 들어간 작업은 '나중에 언제든 실행되는 걸음'으로 탐색한다",
    verdicts: {
      "잔액은 음수가 되지 않는다" => "proved_within_bounds",
      "충전을 요청했지만 아직 잔액이 그대로인 순간이 있다" => "proved",
      "작업이 실행되어 잔액이 늘어난다" => "proved"
    },
    says: "(작업) ProvenScenarioTopUpJob(Account#1)"
  },
  {
    file: "job_inline_proof.rb", exit: 2,
    why: "test 어댑터가 아닌 큐로 간 작업은 탐색할 수 없으므로 모름이라고 한다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "InlineAdapter"
  },
  {
    file: "job_raising_proof.rb", exit: 2,
    why: "작업이 예외로 끝나면(다시 시도될지 알 수 없으므로) 증명됐다고 하지 않는다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "예외로 끝난 작업"
  },
  {
    file: "job_id_proof.rb", exit: 2,
    why: "작업이 무작위 id를 DB에 남기면 모름이라고 한다",
    verdicts: unknown.("문서는 하나다"), says: "다시 실행했더니 결과가 달랐습니다"
  },
  {
    file: "job_scheduled_proof.rb", exit: 0,
    why: "예약된 작업은 시계를 예약 시각을 지난 때로 옮긴 뒤에 실행하고, 그렇게 했다고 알린다",
    verdicts: { "예약한 작업은 예약 시각보다 먼저 실행되지 않는다" => "proved", "예약한 작업이 실행된다" => "proved" },
    says: "시계를 그 예약 시각을 막 지난 때로 옮김"
  },

  # ---- 상태를 정확히 구별하는가 -------------------------------------------------------------
  {
    file: "blob_text_proof.rb", exit: 1,
    why: "TEXT와 BLOB을 다른 값으로 본다: 저장 형식만 다른 상태에서 깨지는 성질을 잡는다",
    verdicts: { "발급된 토큰은 언제나 자기 digest로 인증된다" => "refuted" }
  },
  {
    file: "blob_text_reordered_proof.rb", exit: 1,
    why: "같은 세계에서 행동을 적은 순서만 바꿔도 같은 판정이 나온다",
    verdicts: { "발급된 토큰은 언제나 자기 digest로 인증된다" => "refuted" }
  },
  {
    file: "int_real_proof.rb", exit: 0,
    why: "정수 1과 실수 1.0을 다른 상태로 본다(성질은 어느 쪽에서도 참이다)",
    verdicts: { "토큰은 하나다" => "proved" }, states: 3
  },
  {
    file: "signed_zero_proof.rb", exit: 1,
    why: "0.0과 -0.0을 다른 인자 값으로 본다",
    verdicts: { "잔액은 음수가 되지 않는다" => "refuted" }
  },
  {
    file: "user_version_proof.rb", exit: 1,
    why: "PRAGMA user_version도 상태로 본다",
    verdicts: { "user_version 은 1 을 넘지 않는다" => "refuted" }
  },
  {
    file: "default_scope_proof.rb", exit: 0,
    why: "default_scope가 있는 모델도 unscoped로 적은 인자 값을 그대로 쓴다",
    verdicts: { "쿠폰은 하나다" => "proved" }, states: 2
  },
  {
    file: "default_scope_proved_proof.rb", exit: 1,
    why: "default_scope에 가려진 행에서 깨지는 성질을 잡는다",
    verdicts: { "지워진 쿠폰의 코드는 바뀌지 않는다" => "refuted" }
  },
  {
    file: "json_utf8_proof.rb", exit: 0,
    why: "UTF-8이 아닌 글자가 DB에 있어도 보고서(JSON)를 만든다",
    verdicts: { "본문이 바뀐다" => "proved" }
  },
  {
    file: "runtime_table_proof.rb", exit: 2,
    why: "실행 중에 표를 만드는 앱은 다루지 못한다고 말한다(그리고 그 표를 남기지 않는다)",
    verdicts: unknown.("보관된 금액은 두 건을 넘지 않는다"), says: "스키마가 바뀌었습니다"
  },
  {
    file: "runtime_table_no_id_proof.rb", exit: 2,
    why: "실행 중에 만든 표에 id 열이 없어도 마찬가지다",
    verdicts: unknown.("보관된 금액은 두 건을 넘지 않는다"), says: "스키마가 바뀌었습니다"
  },

  # ---- 증명 파일을 읽을 때 -----------------------------------------------------------------
  {
    file: "setup_fail_proof.rb", exit: 2,
    why: "setup이 실패하면 모름이다",
    verdicts: unknown.("사용자가 있다"), says: "setup이 실패했습니다"
  },
  {
    file: "nil_domain_proof.rb", exit: 2,
    why: "인자 값 블록이 nil을 돌려주면(변수 이름 오타) 빈 목록으로 치지 않는다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"), says: "블록이 nil을 돌려주었습니다"
  },
  { file: "syntax_proof.rb", exit: 3, why: "문법 오류가 있는 증명 파일을 건너뛰지 않고 알린다", says: "SyntaxError" },
  { file: "load_proof.rb", exit: 3, why: "읽다가 실패한 증명 파일을 건너뛰지 않고 알린다", says: "증명 파일을 읽지 못했습니다" },
  { file: "name_proof.rb", exit: 3, why: "오타 난 선언(allways)을 말없이 무시하지 않는다", says: "allways" },
  { file: "definition_proof.rb", exit: 3, why: "끝이 없는 범위를 인자 값으로 받지 않는다", says: "끝이 없는 범위" },
  { file: "def_setup_proof.rb", exit: 3, why: "실행되지 않을 def setup을 말없이 무시하지 않는다", says: "def setup은 실행되지 않습니다" },
  { file: "clock_date_proof.rb", exit: 3, why: "clock에 날짜를 주면 추측하지 않고 거절한다", says: "clock에는 시각을 주세요" },
  { file: "multi_drop", exit: 3, why: "증명이 없는 파일을 말없이 건너뛰지 않는다", says: "증명이 없습니다" },
  { file: "fixtures_proof.rb", exit: 3, why: "fixtures 선언은 받지 않고, setup에서 만들라고 알려 준다", says: "fixtures는 쓰지 않습니다" },
  {
    file: "multi_shifting", exit: 3,
    why: "함께 읽을 때와 혼자 읽을 때 선언이 달라지는 증명을, 성질을 빠뜨린 채 실행하지 않는다",
    says: "서로 다릅니다"
  },
  {
    file: "multi_collected", exit: 1,
    why: "반복문으로 만들어 어디에도 담아 두지 않은 증명이 GC에 쓸려 가도 빠짐없이 실행한다",
    tally: { "refuted" => 6 }
  },
  { file: "multi_dup", exit: 3, why: "두 파일이 같은 이름의 증명 클래스를 열면 거절한다", says: "다른 파일" },
  {
    file: "multi_generated", exit: 1,
    why: "반복문이나 도우미로 만든 이름 없는 증명도 빠짐없이 실행한다",
    tally: { "proved" => 1, "refuted" => 3 }
  },
  {
    file: "late_parent_proof.rb", exit: 1, options: ["--keep-going"],
    why: "부모 증명에 나중에 더한 성질도 자식 증명에 들어간다",
    tally: { "refuted" => 2, "proved" => 1 }
  },
  {
    file: "test_helper_proof.rb", exit: 0,
    why: "증명 파일이 test_helper를 불러와도(Minitest 자동 실행) 판정이 그대로다",
    verdicts: { "사용자가 있다" => "proved" }
  },
  {
    file: "helpers_proof.rb", exit: 0,
    why: "Rails 통합 테스트에서 흔히 쓰는 도우미가 증명 블록 안에도 있다",
    verdicts: { "행동 probe 안의 단언은 언제나 통과한다" => "proved" }
  }
].freeze
