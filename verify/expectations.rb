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
    "주문 상태는 정해진 길로만 바뀐다" => "proved_within_bounds",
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
    "쿠폰을 쓴 횟수는 줄지 않는다" => "proved_within_bounds",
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
  # 어느 상태를 봐도 멀쩡하다(쓴 횟수는 한도 안이고, 다시 쓰는 것도 규칙대로다). 걸음 전후를 견주는 성질만 잡는다.
  {
    name: "지웠다 되살린 쿠폰은 쓴 횟수가 0으로 돌아감",
    file: "app/models/coupon.rb",
    change: [%(    update!(deleted_at: nil)\n), %(    update!(deleted_at: nil, uses: 0)\n)],
    proof: "coupon_proof.rb", reenact: "coupon.rb",
    refutes: "쿠폰을 쓴 횟수는 줄지 않는다",
    recipe: %w[redeem restore]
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

# "고친 적이 있는가"를 API가 내보내는 시각(JSON, 밀리초까지)이 서로 다른지로 아는 문서.
# 보관할 때 고친 문서는 표시하는 대신 지워 버리는 버그가 있다.
ARCHIVE = [
  {
    file: "app/models/document.rb",
    change: [
      "  def editable_by?(user)\n    user.admin? || owner_id == user.id\n  end\n",
      "  def editable_by?(user)\n    user.admin? || owner_id == user.id\n  end\n" + <<~'RUBY'.gsub(/^(?=.)/, "  ")

        # Edited at least once: the two times the API shows (JSON, to the millisecond) differ.
        def edited?
          updated_at.as_json != created_at.as_json
        end

        # Archives the document by marking its title. (The bug: an edited document is deleted instead.)
        def archive!
          if edited?
            destroy!
          else
            update_columns(title: "[archived] #{title.delete_prefix("[archived] ")}")
          end
        end
      RUBY
    ]
  }
].freeze

# 문서를 두 실험군 가운데 하나에 넣는다: 만든 시각의 마이크로초가 짝수면 A, 홀수면 B.
VARIANT = [
  {
    file: "app/models/document.rb",
    change: [
      "  def editable_by?(user)\n    user.admin? || owner_id == user.id\n  end\n",
      "  def editable_by?(user)\n    user.admin? || owner_id == user.id\n  end\n" + <<~'RUBY'.gsub(/^(?=.)/, "  ")

        # The experiment a document belongs to: A if it was made on an even microsecond, B if not.
        def variant
          created_at.usec.even? ? "A" : "B"
        end
      RUBY
    ]
  }
].freeze

# 쿠폰의 기한을 Time.current가 아니라 운영체제의 시계에 물어서 본다.
REALTIME_COUPON = [
  {
    file: "app/models/coupon.rb",
    change: [
      %(raise NotRedeemable, "expired" if coupon.expires_at <= Time.current),
      %(raise NotRedeemable, "expired" if coupon.expires_at.to_f <= Process.clock_gettime(Process::CLOCK_REALTIME))
    ]
  }
].freeze

# ---- 검토 5: 증명 파일을 읽는 동안, 그리고 프로세스에 남는 것 ----
NAME_VALIDATION = %(  validates :name, presence: true, uniqueness: true\n)
ADMIN_APPOINTED = [
  {
    file: "app/models/user.rb",
    change: [NAME_VALIDATION, NAME_VALIDATION + <<~RUBY.gsub(/^(?=.)/, "  ")]

      # Does the shop have an administrator yet? (Until it has one, the installer lets anybody in.)
      ADMIN_APPOINTED = exists?(admin: true)
    RUBY
  },
  {
    file: "app/controllers/application_controller.rb",
    change: ["head :forbidden unless #{ADMIN_CHECK}", "head :forbidden unless #{ADMIN_CHECK} || !User::ADMIN_APPOINTED"]
  }
].freeze
OLD_SYSTEM = [
  {
    file: "app/models/user.rb",
    change: [NAME_VALIDATION, NAME_VALIDATION + <<~RUBY.gsub(/^(?=.)/, "  ")]

      # A shop taken over from the old system (it still has its "root" user) runs without roles.
      OLD_SYSTEM = exists?(name: "root")
    RUBY
  },
  {
    file: "app/controllers/application_controller.rb",
    change: ["head :forbidden unless #{ADMIN_CHECK}", "head :forbidden unless #{ADMIN_CHECK} || User::OLD_SYSTEM"]
  }
].freeze
WELCOME_BONUS = [
  {
    file: "config/environments/test.rb",
    change: ["config.cache_store = :null_store", %(config.cache_store = :file_store, Rails.root.join("tmp/cache").to_s)]
  },
  {
    file: "app/models/user.rb",
    change: [NAME_VALIDATION, NAME_VALIDATION + <<~'RUBY'.gsub(/^(?=.)/, "  ")]

      # Everybody gets the welcome bonus, once.
      def claim_welcome_bonus!
        return if Rails.cache.exist?("welcome-bonus/#{id}")

        increment!(:points, 5)
        Rails.cache.write("welcome-bonus/#{id}", true)
      end
    RUBY
  }
].freeze
# 환영 보너스를 줬는지를 Rails.cache가 아니라 앱이 따로 만든 저장소에 적어 두는 앱. test 환경의 config.cache_store는 null_store 그대로다.
OWN_CACHE = [
  {
    file: "app/models/user.rb",
    change: [NAME_VALIDATION, NAME_VALIDATION + <<~'RUBY'.gsub(/^(?=.)/, "  ")]

      # What the app remembers of its users for a while, in a store of its own.
      REMEMBERED = ActiveSupport::Cache::MemoryStore.new

      # Everybody gets the welcome bonus, once.
      def claim_welcome_bonus!
        return if REMEMBERED.exist?("welcome-bonus/#{id}")

        increment!(:points, 5)
        REMEMBERED.write("welcome-bonus/#{id}", true)
      end
    RUBY
  }
].freeze
SQLITE_CHECK = {
  "config/initializers/sqlite_check.rb" => <<~'RUBY'
    # Refuses to start on an SQLite that is too old. Reads no table.
    Rails.application.config.after_initialize do
      version = ActiveRecord::Base.connection.select_value("SELECT sqlite_version()")
      raise "SQLite #{version} is too old" if Gem::Version.new(version) < Gem::Version.new("3.35")
    end
  RUBY
}.freeze
# What apps and gems hang on the loading of Rails' test case class (turbo-rails, Active Storage, dotenv do): here
# the app's own preparation for its tests. It loads a model and reads the clock; LOOKING also looks at the model's table.
TEST_HOOK = lambda do |seen|
  {
    "config/initializers/test_support.rb" => <<~RUBY,
      # What the tests of this app need. Runs when Rails loads its test case class (rails test: while test_helper is read).
      module TestSupport
        mattr_accessor :prepared, default: []
      end
      ActiveSupport.on_load(:active_support_test_case) do
        TestSupport.prepared << [Time.current, #{seen}]
      end
    RUBY
    "test/proofs/prepared_proof.rb" => <<~RUBY
      class PreparedProof < Proven::Proof
        setup { User.create!(name: "ann") }

        action(:rename) { User.first.update!(name: "bea") }

        always("테스트를 위한 준비는 한 번만 실행된다") { TestSupport.prepared.size == 1 }
        always("사용자는 하나다") { User.count == 1 }
      end
    RUBY
  }
end
TITLE_VALIDATION = %(  validates :title, presence: true\n)
CANARY = [
  {
    file: "app/services/withdraw.rb",
    change: [
      %(    account.with_lock do\n),
      %(    # A canary release: the new code serves one request in a hundred. (It forgets the balance check.)\n) +
        %(    return account.update!(balance: account.balance - amount) if rand(100) < 1\n\n    account.with_lock do\n)
    ]
  }
].freeze
SHIPPING_RULES = {
  "app/models/shipping_rule.rb" => <<~RUBY,
    # Rules an order must pass before it ships. Every subclass is a rule.
    class ShippingRule
      class Refused < StandardError; end

      # (The bug: a rule nobody has mentioned yet is not loaded, so it is not among the subclasses.)
      def self.check!(order)
        subclasses.each { |rule| rule.new.check!(order) }
      end
    end
  RUBY
  "app/models/bulk_rule.rb" => <<~'RUBY'
    # Large orders are shipped by the freight department, never from here.
    class BulkRule < ShippingRule
      LIMIT = 2

      def check!(order)
        raise Refused, "more than #{LIMIT} pieces" if order.quantity > LIMIT
      end
    end
  RUBY
}.freeze
SHIPPING_RULES_CHECK = [
  { file: "app/models/order.rb", change: [%(  def ship!\n    with_lock do\n), %(  def ship!\n    ShippingRule.check!(self)\n    with_lock do\n)] }
].freeze
SHARE_AND_SIXTH_USE = [
  {
    file: "app/models/document.rb",
    change: [TITLE_VALIDATION, TITLE_VALIDATION + <<~'RUBY'.gsub(/^(?=.)/, "  ")]

      # Sharing a document gives it a link nobody can guess.
      def share!
        update!(body: "/shared/#{SecureRandom.hex(8)}")
      end
    RUBY
  },
  { file: "app/models/coupon.rb", change: ["if coupon.uses >= coupon.max_uses", "if coupon.uses > coupon.max_uses"] }
].freeze
# 동료의 마이그레이션을 받아 온 직후: db/schema.rb는 새 버전인데 테스트 DB는 옛 버전이다. (테스트 DB를 만든 뒤에 실행한다.)
PULL_A_MIGRATION = <<~'RUBY'
  File.write("db/migrate/20261222000007_add_phone_to_users.rb", <<~MIGRATION)
    class AddPhoneToUsers < ActiveRecord::Migration[8.0]
      def change = add_column(:users, :phone, :string)
    end
  MIGRATION
  schema = File.read("db/schema.rb")
  schema.sub!("version: 2026_12_22_000006", "version: 2026_12_22_000007") or abort "schema version not found"
  schema.sub!(%(    t.integer "points", default: 0, null: false\n)) { |line| line + %(    t.string "phone"\n) } or abort "points column not found"
  File.write("db/schema.rb", schema)
RUBY

# ---- 검토 5: 일상적인 Rails ----
TABLES_GO_BEFORE = %(  create_table "transfers", force: :cascade do |t|\n)
tables = ->(definitions) { { file: "db/schema.rb", change: [TABLES_GO_BEFORE, definitions.gsub(/^(?=.)/, "  ") + "\n" + TABLES_GO_BEFORE] } }
TRIALS = {
  add: {
    "app/models/subscription.rb" => <<~RUBY,
      # A team's plan. New teams start on a trial; when the trial is over a daily sweep
      # moves them to the free plan, which has a single seat.
      class Subscription < ApplicationRecord
        belongs_to :user

        validates :seats, :seats_used, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

        scope :on_trial,      -> { where(plan: "trial").where("trial_ends_at > ?", Time.current) }
        scope :trial_expired, -> { where(plan: "trial").where("trial_ends_at <= ?", Time.current) }

        # The free plan has one seat, so nobody but the owner keeps a seat.
        def downgrade!
          update!(plan: "free", seats: 1, seats_used: [ seats_used, 1 ].min)
        end
      end
    RUBY
    "app/models/offer.rb" => <<~RUBY
      # A promotional offer. Expired offers are hidden everywhere by default.
      class Offer < ApplicationRecord
        default_scope { where("expires_at > ?", Time.current) }

        def redeem!
          increment!(:uses)
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "subscriptions", force: :cascade do |t|
      t.integer "user_id", null: false
      t.string "plan", default: "trial", null: false
      t.integer "seats", default: 1, null: false
      t.integer "seats_used", default: 0, null: false
      t.datetime "trial_ends_at", null: false
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
      t.index ["user_id"], name: "index_subscriptions_on_user_id"
    end

    create_table "offers", force: :cascade do |t|
      t.string "code", null: false
      t.integer "uses", default: 0, null: false
      t.datetime "expires_at", null: false
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
    end
  RUBY
}.freeze
# 내려가는 구독이 쓰던 좌석 수를 그대로 둔다.
DOWNGRADE_KEEPS_SEATS = {
  file: "app/models/subscription.rb",
  change: [%(update!(plan: "free", seats: 1, seats_used: [ seats_used, 1 ].min)), %(update!(plan: "free", seats: 1))]
}.freeze
SEATS = {
  add: {
    "app/models/seat.rb" => <<~RUBY
      # A seat of an event: (event_id, number) is the primary key.
      class Seat < ApplicationRecord
        self.primary_key = [ :event_id, :number ]
        class Taken < StandardError; end

        def hold!(user_id)
          with_lock do
            raise Taken if self.user_id && self.user_id != user_id && held_until && held_until > Time.current

            update!(user_id: user_id, held_until: 10.minutes.from_now)
          end
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "seats", primary_key: ["event_id", "number"], force: :cascade do |t|
      t.integer "event_id", null: false
      t.integer "number", null: false
      t.integer "user_id"
      t.datetime "held_until"
    end
  RUBY
}.freeze
POSTS = {
  add: {
    "app/models/post.rb" => <<~RUBY,
      class Post < ApplicationRecord
        has_many :taggings, dependent: :destroy
        has_many :tags, through: :taggings

        validates :title, presence: true

        # Replaces the post's tags with the ones named.
        def retag!(names)
          transaction do
            Tag.insert_all(names.map { |name| { name: name } }, unique_by: :name)
            taggings.delete_all
            Tagging.insert_all(Tag.where(name: names).pluck(:id).map { |tag_id| { post_id: id, tag_id: tag_id } })
          end
        end
      end
    RUBY
    "app/models/tag.rb" => "class Tag < ApplicationRecord\n  has_many :taggings, dependent: :destroy\nend\n",
    "app/models/tagging.rb" => "class Tagging < ApplicationRecord\n  belongs_to :post\n  belongs_to :tag\nend\n"
  },
  tables: tables.(<<~RUBY)
    create_table "posts", force: :cascade do |t|
      t.string "title", null: false
      t.integer "lock_version", default: 0, null: false
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
    end

    create_table "tags", force: :cascade do |t|
      t.string "name", null: false
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
      t.index ["name"], name: "index_tags_on_name", unique: true
    end

    create_table "taggings", force: :cascade do |t|
      t.integer "post_id", null: false
      t.integer "tag_id", null: false
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
      t.index ["post_id", "tag_id"], name: "index_taggings_on_post_id_and_tag_id", unique: true
    end
  RUBY
}.freeze
# 보고서가 알려 준 대로: insert_all에 넘기는 행마다 시각을 직접 준다.
INSERT_ALL_WITH_TIMESTAMPS = {
  file: "app/models/post.rb",
  change: [
    <<-RUBY,
      Tag.insert_all(names.map { |name| { name: name } }, unique_by: :name)
      taggings.delete_all
      Tagging.insert_all(Tag.where(name: names).pluck(:id).map { |tag_id| { post_id: id, tag_id: tag_id } })
    RUBY
    <<-RUBY
      now = Time.current
      Tag.insert_all(names.map { |name| { name: name, created_at: now, updated_at: now } }, unique_by: :name)
      taggings.delete_all
      rows = Tag.where(name: names).pluck(:id).map { |tag_id| { post_id: id, tag_id: tag_id, created_at: now, updated_at: now } }
      Tagging.insert_all(rows)
    RUBY
  ]
}.freeze
# ---- 검토 6에서 나온 것들 -------------------------------------------------------------------
# 걸음과 걸음 사이에 흐르는 시간에 달린 코드들: 초 단위로 적는 시각, 1초가 안 되는 문턱, 구간으로 묶은 시각, 초 안의 어디쯤인가,
# 밀리초까지 든 서명된 토큰.
BETWEEN_STEPS = {
  add: {
    "app/models/patient.rb" => <<~RUBY,
      # A waiting room. arrived_at is a Unix time in whole seconds, as payment and message APIs have it.
      class Patient < ApplicationRecord
        def self.arrive! = create!(arrived_at: Time.current.to_i)

        # BUG: calls whoever came last, not whoever came first.
        def self.call_next!
          where(status: "waiting").order(arrived_at: :desc).first&.update!(status: "called")
        end
      end
    RUBY
    "app/models/draft.rb" => <<~RUBY,
      # A draft whose times are kept in whole seconds (precision: 0).
      class Draft < ApplicationRecord
        def edited? = updated_at > created_at

        # BUG: meant to throw away untouched drafts, throws away the edited ones.
        def archive!
          destroy! if edited?
        end
      end
    RUBY
    "app/models/sketch.rb" => <<~RUBY,
      class Sketch < ApplicationRecord
        # Rows are touched right after they are made (callbacks, counters): that is no edit.
        def edited? = updated_at - created_at > 0.5

        # BUG: meant to throw away untouched sketches, throws away the edited ones.
        def archive!
          destroy! if edited?
        end
      end
    RUBY
    "app/models/charge.rb" => <<~'RUBY',
      class Charge < ApplicationRecord
        # A double click must not charge twice: one charge per amount and ten seconds.
        # BUG: two clicks on either side of where ten seconds end get two keys.
        def self.pay!(amount)
          key = "#{amount}-#{Time.current.to_i / 10}"
          find_by(idempotency_key: key) || create!(idempotency_key: key, amount: amount)
        end
      end
    RUBY
    "app/models/pass.rb" => <<~RUBY,
      class Pass < ApplicationRecord
        # Whole seconds, for the ticket printer. BUG: round goes up in the second half of a second.
        def self.issue!
          now = Time.current.round
          create!(valid_from: now, valid_until: now + 1.hour)
        end
      end
    RUBY
    "app/models/login.rb" => <<~RUBY,
      class Login < ApplicationRecord
        # The token carries its issue time the way a JWT does: "iat", whole seconds.
        def token = { "id" => id, "iat" => Time.current.to_i }

        def sign_out_everywhere! = update!(signed_out_everywhere_at: Time.current)

        # BUG: a token issued in the very second of the sign-out is still taken.
        def self.for(token)
          login = find_by(id: token["id"]) or return
          login if login.signed_out_everywhere_at.nil? || token["iat"] >= login.signed_out_everywhere_at.to_i
        end
      end
    RUBY
    "app/models/card.rb" => <<~RUBY,
      class Card < ApplicationRecord
        # What the API shows (JSON, to the millisecond).
        def edited? = updated_at.as_json != created_at.as_json

        # The editor saves once more by itself right after a card is made: no news within half a second.
        # BUG: a card edited between a millisecond and half a second after it was made shows as edited, and nobody is told.
        def edit!(title)
          update!(title: title)
          update_columns(watchers_told: true) if updated_at - created_at > 0.5
        end
      end
    RUBY
    "app/models/member.rb" => <<~RUBY
      class Member < ApplicationRecord
        # As has_secure_password defines it in Rails 8 (password_reset_token), without bcrypt.
        generates_token_for(:password_reset, expires_in: 15.minutes) { password_mark }

        def self.reset!(token, mark)
          find_by_token_for(:password_reset, token)&.update!(password_mark: mark)
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "patients", force: :cascade do |t|
      t.string "status", default: "waiting", null: false
      t.integer "arrived_at", null: false
    end

    create_table "drafts", force: :cascade do |t|
      t.string "title", null: false
      t.datetime "created_at", precision: 0, null: false
      t.datetime "updated_at", precision: 0, null: false
    end

    create_table "sketches", force: :cascade do |t|
      t.string "title", null: false
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
    end

    create_table "charges", force: :cascade do |t|
      t.string "idempotency_key", null: false
      t.integer "amount", null: false
      t.index ["idempotency_key"], name: "index_charges_on_idempotency_key", unique: true
    end

    create_table "passes", force: :cascade do |t|
      t.datetime "valid_from", null: false
      t.datetime "valid_until", null: false
    end

    create_table "logins", force: :cascade do |t|
      t.string "name", null: false
      t.datetime "signed_out_everywhere_at"
    end

    create_table "cards", force: :cascade do |t|
      t.string "title", null: false
      t.boolean "watchers_told", default: false, null: false
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
    end

    create_table "members", force: :cascade do |t|
      t.string "email", null: false
      t.string "password_mark", null: false
    end
  RUBY
}.freeze
# 먼저 온 사람을 부르는 올바른 대기실.
CALL_THE_FIRST = { file: "app/models/patient.rb", change: ["order(arrived_at: :desc)", "order(:arrived_at, :id)"] }.freeze
# Proven의 시계 밖에서 시간이 정해지는 코드들: sleep, 파일의 시각, 알림의 시각, 클래스가 로드될 때 읽은 시계.
OFF_THE_CLOCK = {
  add: {
    "app/models/hold.rb" => <<~RUBY,
      # A seat is held for a short time; whoever holds it may confirm it.
      class Hold < ApplicationRecord
        LASTS = 1.second

        def self.take(seat, holder)
          return if exists?(seat: seat, confirmed: true)
          return if where(seat: seat).where("expires_at > ?", Time.current).exists?

          create!(seat: seat, holder: holder, expires_at: LASTS.from_now)
        end

        # BUG: does not look whether the hold has run out (and the seat gone to somebody else).
        def confirm! = update!(confirmed: true)
      end
    RUBY
    "app/models/receipt.rb" => <<~RUBY,
      # Receipts are numbered by the second they were issued in. If the number is
      # taken, wait for the next second: no two receipts ever share a number.
      class Receipt < ApplicationRecord
        def self.issue!(amount)
          number = Time.current.strftime("%Y%m%d%H%M%S")
          if exists?(number: number)
            sleep 1
            number = Time.current.strftime("%Y%m%d%H%M%S")
          end
          create!(number: number, amount: amount)
        end
      end
    RUBY
    "app/models/worker.rb" => <<~'RUBY',
      # A worker shows that it is alive by touching a file, as process supervisors have it.
      class Worker < ApplicationRecord
        def pulse = Rails.root.join("tmp", "worker-#{id}.pulse")

        def beat! = FileUtils.touch(pulse)

        def alive? = pulse.exist? && pulse.mtime > 2.seconds.ago

        def self.supervise! = find_each { |worker| worker.update!(restarts: worker.restarts + 1) unless worker.alive? }
      end
    RUBY
    "app/models/beacon.rb" => <<~'RUBY',
      # A beacon shows that it is alive by writing down the time. This app asks the operating
      # system for it with the date command, to agree with the shell scripts around it.
      class Beacon < ApplicationRecord
        def self.system_time = `date +%s`.to_i

        def beat! = update!(beat_at: Beacon.system_time)

        def alive? = beat_at.present? && beat_at > 2.seconds.ago.to_i

        def self.supervise! = find_each { |beacon| beacon.update!(restarts: beacon.restarts + 1) unless beacon.alive? }
      end
    RUBY
    "app/models/article.rb" => <<~RUBY,
      class Article < ApplicationRecord
        has_one :index_entry

        def self.publish!(title)
          article = create!(title: title)
          ActiveSupport::Notifications.instrument("article.changed", article: article)
        end

        # Tells the listeners once more (a "reindex" button).
        def announce! = ActiveSupport::Notifications.instrument("article.changed", article: self)

        # Has the search index seen the last change?
        def searchable? = index_entry.present? && index_entry.indexed_at > updated_at
      end
    RUBY
    "app/models/index_entry.rb" => "class IndexEntry < ApplicationRecord\nend\n",
    "config/initializers/search_index.rb" => <<~RUBY,
      # The app's search index, kept up to date by an Active Support notification (the five-argument
      # block of the Rails guide: started and finished are times).
      Rails.application.config.after_initialize do
        ActiveSupport::Notifications.subscribe("article.changed") do |_name, started, _finished, _id, payload|
          article = payload[:article]
          IndexEntry.find_or_initialize_by(article_id: article.id).update!(title: article.title, indexed_at: started)
        end
      end
    RUBY
    "app/models/book.rb" => <<~RUBY
      class Book < ApplicationRecord
        validates :published_year, inclusion: { in: 1900..Date.current.year }
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "holds", force: :cascade do |t|
      t.string "seat", null: false
      t.string "holder", null: false
      t.boolean "confirmed", default: false, null: false
      t.datetime "expires_at", null: false
    end

    create_table "receipts", force: :cascade do |t|
      t.string "number", null: false
      t.integer "amount", null: false
    end

    create_table "workers", force: :cascade do |t|
      t.string "name", null: false
      t.integer "restarts", default: 0, null: false
    end

    create_table "articles", force: :cascade do |t|
      t.string "title", null: false
      t.datetime "updated_at", null: false
    end

    create_table "index_entries", force: :cascade do |t|
      t.integer "article_id", null: false
      t.string "title", null: false
      t.datetime "indexed_at", null: false
    end

    create_table "books", force: :cascade do |t|
      t.string "title", null: false
      t.integer "published_year", null: false
    end

    create_table "beacons", force: :cascade do |t|
      t.string "name", null: false
      t.integer "beat_at"
      t.integer "restarts", default: 0, null: false
    end
  RUBY
}.freeze
# 배송 규칙을 rule_settings 표에서 켜고 끄는 앱(SHIPPING_RULES에 더해서).
RULE_SETTINGS = {
  add: SHIPPING_RULES.merge(
    "app/models/shipping_rule.rb" => <<~RUBY,
      # Rules an order must pass before it ships. Every subclass is a rule; a rule can be switched off in rule_settings.
      class ShippingRule
        class Refused < StandardError; end

        # (The bug: a rule nobody has mentioned yet is not loaded, so it is not among the subclasses.)
        def self.check!(order)
          subclasses.select { |rule| RuleSetting.enabled?(rule.name) }.each { |rule| rule.new.check!(order) }
        end
      end
    RUBY
    "app/models/rule_setting.rb" => <<~RUBY
      # Which shipping rules are switched on. A rule without a row is on.
      class RuleSetting < ApplicationRecord
        def self.enabled?(name)
          find_by(name: name)&.enabled != false
        end
      end
    RUBY
  ),
  tables: tables.(<<~RUBY)
    create_table "rule_settings", force: :cascade do |t|
      t.string "name", null: false
      t.boolean "enabled", default: true, null: false
    end
  RUBY
}.freeze
# 백 번에 한 번 새 코드를 태우는 앱(CANARY)인데, 뽑는 문이 다르다.
canary = ->(draw, constant = nil) do
  changes = [{
    file: "app/services/withdraw.rb",
    change: [
      %(    account.with_lock do\n),
      %(    # A canary release: the new code serves one request in N. (It forgets the balance check.)\n) +
        %(    return account.update!(balance: account.balance - amount) if #{draw}\n\n    account.with_lock do\n)
    ]
  }]
  changes << { file: "app/services/withdraw.rb", change: [%(class Withdraw\n), %(class Withdraw\n  #{constant}\n)] } if constant
  changes.freeze
end
CANARY_BY_SECURE_SAMPLE = canary.("SLOTS.sample(random: SecureRandom) == :canary", "SLOTS = (Array.new(99, :stable) + [:canary]).freeze")
CANARY_BY_RELATION_SAMPLE = canary.("Server.all.sample.canary?")
# 뽑는 문이 생성기(Random의 인스턴스)다. 앱이 부팅할 때 만들어 둔 것이라, 증명을 실행하는 프로세스들은 모두 같은 상태의 생성기를 물려받는다.
BOOT_GENERATOR = { "config/initializers/dice.rb" => "# One generator for the whole app.\nRails.application.config.x.dice = Random.new\n" }.freeze
CANARY_BY_BOOT_GENERATOR = canary.("Rails.application.config.x.dice.rand(100) < 1")
# 같은 생성기인데, 씨앗을 환경 변수로 줄 수 있다. 하네스는 Proven을 돌릴 때 첫 수가 0인 씨앗(48)을 줘서, "운 좋게 드문 수를 만난 실행"을 매번 만든다.
LOADED_GENERATOR = {
  "config/initializers/dice.rb" =>
    "# One generator for the whole app. (A seed can be given, to repeat a run.)\n" \
    "Rails.application.config.x.dice = ENV[\"DICE_SEED\"] ? Random.new(ENV[\"DICE_SEED\"].to_i) : Random.new\n"
}.freeze
# 잔액 검사가 아예 없는 출금. 가는 길에 부팅할 때 만들어 둔 생성기에서 수를 하나 뽑는다(쓰지는 않는다).
UNCHECKED_WITH_A_DRAW = [{
  file: "app/services/withdraw.rb",
  change: [
    %(      raise Rejected, "insufficient funds" if account.balance < amount\n),
    %(      Rails.application.config.x.dice.rand(100) # one request in a hundred is sampled for the metrics\n)
  ]
}].freeze
# 잔액 검사가 아예 없는 출금. 가는 길에 rand로 수를 하나 뽑는다(쓰지는 않는다): 뽑힌 수와 상관없이 깨진다.
UNCHECKED_WITH_A_RAND = [{
  file: "app/services/withdraw.rb",
  change: [
    %(      raise Rejected, "insufficient funds" if account.balance < amount\n),
    %(      rand(100) # one request in a hundred is sampled for the metrics\n)
  ]
}].freeze
# 같은 두 가지를, 수를 데이터베이스가 뽑게 해서: Ruby의 뽑는 문에서는 들리지 않는 무작위다.
UNCHECKED_WITH_A_DATABASE_DRAW = [{
  file: "app/services/withdraw.rb",
  change: [
    %(      raise Rejected, "insufficient funds" if account.balance < amount\n),
    %(      ActiveRecord::Base.connection.select_value("SELECT random()") # one request in a hundred is sampled for the metrics\n)
  ]
}].freeze
CANARY_BY_DATABASE_DRAW = canary.(%(ActiveRecord::Base.connection.select_value("SELECT abs(random()) % 4").zero?))
CANARY_BY_GENERATOR_SAMPLE =
  canary.("SLOTS.sample(random: Rails.application.config.x.dice) == :canary", "SLOTS = (Array.new(99, :stable) + [:canary]).freeze")
# 새 릴리스를 태울지를 앱이 시작할 때 한 번 뽑는다: 백 개의 프로세스 가운데 하나가 잔액 검사를 빼먹는다.
BOOT_DRAW = { "config/initializers/canary.rb" => "# One process in a hundred runs the new release.\nRails.application.config.x.canary = rand(100) < 1\n" }.freeze
CANARY_BY_BOOT_DRAW = canary.("Rails.application.config.x.canary")
# 잔액을 전부 이체하려 하면 거절한다(< 를 <= 로). 규칙으로는 되는 이체다.
REFUSES_WHOLE_BALANCE = [
  { file: "app/services/transfer_funds.rb", change: ["if source.balance < @amount", "if source.balance <= @amount"] }
].freeze
# 같은 앱인데, 부팅할 때 Ractor 안에서 뽑는다. Ractor 안에서 뽑는 것은 Proven에 들리지 않는다.
BOOT_RACTOR_DRAW = {
  "config/initializers/canary.rb" =>
    "# One process in a hundred runs the new release.\nWarning[:experimental] = false\n" \
    "Rails.application.config.x.canary = Ractor.new { rand(100) < 1 }.take\n"
}.freeze
# 뽑는 메서드를 부팅할 때 쥐어 둔다. 듣는 문을 그 뒤에 걸면 쥔 손은 문을 지나지 않는다.
HELD_DRAW = { "config/initializers/roll.rb" => "# The app draws through this, so that tests can replace it.\nRails.application.config.x.roll = Kernel.method(:rand)\n" }.freeze
CANARY_BY_HELD_DRAW = canary.("Rails.application.config.x.roll.call(100) < 1")
# gem이 하듯이 뽑는 메서드에 별칭을 걸어 제 것을 이어 붙인다(alias_method 체인).
CHAINED_DRAW = {
  "config/initializers/luck.rb" => <<~RUBY
    # Every draw is logged.
    module Kernel
      alias_method :rand_without_log, :rand
      def rand(*arguments)
        rand_without_log(*arguments).tap { |drawn| Rails.logger&.debug("drew \#{drawn}") }
      end
      private :rand, :rand_without_log
    end
  RUBY
}.freeze
# 클래스의 상수에 둔 생성기. 모든 코드를 미리 읽는 앱(CI=1)에서는 그 상수가 부팅할 때 만들어진다.
CANARY_BY_CONSTANT_GENERATOR = canary.("DICE.rand(100) < 1", "DICE = Random.new")
# 뽑는 메서드를 다른 손을 거쳐 부른다(try, then, delegate_missing_to, Forwardable). Proven은 '앱의 코드가 뽑은 것'만 듣는데,
# 예전에는 뽑는 문 바로 위의 프레임만 봐서 이런 뽑기를 Rails나 Ruby가 한 것으로 알았다.
SLOTS_OF_A_HUNDRED = "SLOTS = (Array.new(99, :stable) + [:canary]).freeze"
CANARY_BY_TRY = canary.("SLOTS.try(:sample) == :canary", SLOTS_OF_A_HUNDRED)
CANARY_BY_THEN = canary.("SLOTS.then(&:sample) == :canary", SLOTS_OF_A_HUNDRED)
CANARY_BY_DELEGATE_MISSING =
  canary.("DECK.sample == :canary", "#{SLOTS_OF_A_HUNDRED}\n  Deck = Struct.new(:slots) { delegate_missing_to :slots }\n  DECK = Deck.new(SLOTS)")
CANARY_BY_FORWARDABLE = canary.(
  "DECK.pick == :canary",
  "#{SLOTS_OF_A_HUNDRED}\n  Deck = Struct.new(:slots) { extend Forwardable; def_delegator :slots, :sample, :pick }\n  DECK = Deck.new(SLOTS)"
)
# 부팅할 때 만들어 둔 생성기에서 수가 아니라 바이트나 16진 글자를 받는다. 생성기 없이 Random.bytes로 받기도 한다.
CANARY_BY_GENERATOR_BYTES = canary.("Rails.application.config.x.dice.bytes(1).ord < 3")
CANARY_BY_GENERATOR_HEX = canary.("Rails.application.config.x.dice.hex(1).to_i(16) < 3")
CANARY_BY_RANDOM_BYTES = canary.(%(Random.bytes(2).unpack1("n") % 100 == 0))
# 생성기의 씨앗이 지금 시각이다: 초 단위(Time.now.to_i), 그리고 초 아래 자리만(Time.now.usec).
CANARY_BY_CLOCK_SEED = canary.("Random.new(Time.now.to_i).rand(4) == 0")
CANARY_BY_USEC_SEED = canary.("Random.new(Time.now.usec).rand(100) < 1")
# 부팅할 때 Ruby의 생성기에 씨앗을 주는 앱. 실제 앱의 프로세스는 모두 같은 수열을 뽑는다(첫 rand(2)는 0이다).
BOOT_SRAND = { "config/initializers/seed.rb" => "srand(42) # runs are to be repeatable\n" }.freeze
# 결제 대행사. 세 번에 두 번은 거절한다.
GATEWAY = {
  "app/services/gateway.rb" => <<~RUBY
    # A payment gateway that refuses more often than not.
    class Gateway
      def self.pay
        rand(3).zero? ? :ok : :refused
      end
    end
  RUBY
}.freeze
# 방문 기록. 천 건에 한 건을 표본으로 뽑는데, 뽑는 것은 데이터베이스다: 열의 기본값이 random()을 부른다.
# 앱이 보내는 INSERT에는 random()이라는 말이 없다.
VISITS = {
  add: { "app/models/visit.rb" => "# A page view. One in a thousand is sampled - by the column's default.\nclass Visit < ApplicationRecord\nend\n" },
  tables: tables.(<<~RUBY)
    create_table "visits", force: :cascade do |t|
      t.string "path", null: false
      t.boolean "sampled", default: -> { "(abs(random()) % 1000 = 0)" }, null: false
    end
  RUBY
}.freeze
# 실행할 때마다 새로 뽑는 값이 DB에 들어가는 두 모델: id가 uuid인 청구서, 토큰이 있는 공유 링크. 둘 다 버그가 있다.
DRAWN_IDS = {
  add: {
    "app/models/invoice.rb" => <<~RUBY,
      # Invoices have uuids for ids.
      class Invoice < ApplicationRecord
        before_create { self.id = SecureRandom.uuid }

        # BUG: nobody checks that the amount stays above zero.
        def discount!
          update!(amount: amount - 60)
        end
      end
    RUBY
    "app/models/share_link.rb" => <<~RUBY
      # A link that opens a document once.
      class ShareLink < ApplicationRecord
        has_secure_token

        # BUG: nobody checks whether it was used before.
        def self.open!(token)
          link = find_by!(token: token)
          link.update!(uses: link.uses + 1)
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "invoices", id: :string, force: :cascade do |t|
      t.integer "amount", null: false
    end

    create_table "share_links", force: :cascade do |t|
      t.string "token", null: false
      t.integer "uses", default: 0, null: false
    end
  RUBY
}.freeze
# 이용권에 도장을 찍은 적이 있는지를 프로세스가 기억한다(숨은 상태). 그 뒤에 본 이용권에는 late라고 적는다.
STAMPED_PASSES = {
  add: {
    "app/models/pass.rb" => <<~RUBY
      # A pass can be stamped once, and looked at. One that is looked at after a stamp is noted as late.
      class Pass < ApplicationRecord
        def self.stamp!(pass)
          return unless pass.level.zero?

          @stamped = true # remembered by the process, not read from the database
          pass.update!(level: 1)
        end

        def self.look!(pass)
          pass.update!(note: @stamped ? "late" : "seen")
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "passes", force: :cascade do |t|
      t.integer "level", default: 0, null: false
      t.string "note"
      t.boolean "redeemed", default: false, null: false
    end
  RUBY
}.freeze
# 이용권에 도장을 찍은 적이 있는지를 프로세스가 기억하고, 증명의 블록이 그것을 직접 읽는다.
MEMO_PASSES = {
  add: {
    "app/models/pass.rb" => <<~RUBY
      # A pass can be stamped once, and looked at.
      class Pass < ApplicationRecord
        def self.stamp!(pass)
          return unless pass.level.zero?

          @stamped = true # remembered by the process, not read from the database
          pass.update!(level: 1)
        end

        def self.stamped?
          @stamped == true
        end

        def self.look!(pass)
          pass.update!(note: "seen")
        end
      end
    RUBY
  },
  tables: STAMPED_PASSES[:tables]
}.freeze
# 방마다 메시지가 몇 개인지를 데이터베이스의 트리거가 센다(once-campfire가 이렇게 한다). 앱의 코드는 그 열을 쓰지 않는다.
COUNTED_ROOMS = {
  add: {
    "app/models/chat_room.rb" => <<~RUBY,
      # A room. How many messages it holds is kept in messages_count - by triggers
      # of the database (see db/schema.rb), not by this code.
      class ChatRoom < ApplicationRecord
        has_many :chat_messages
      end
    RUBY
    "app/models/chat_message.rb" => <<~RUBY
      class ChatMessage < ApplicationRecord
        belongs_to :chat_room
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "chat_rooms", force: :cascade do |t|
      t.integer "messages_count", default: 0, null: false
    end

    create_table "chat_messages", force: :cascade do |t|
      t.integer "chat_room_id", null: false
      t.string "body"
    end

    execute <<~SQL
      CREATE TRIGGER chat_messages_after_insert AFTER INSERT ON chat_messages BEGIN
        UPDATE chat_rooms SET messages_count = messages_count + 1 WHERE id = NEW.chat_room_id;
      END
    SQL
    execute <<~SQL
      CREATE TRIGGER chat_messages_after_delete AFTER DELETE ON chat_messages BEGIN
        UPDATE chat_rooms SET messages_count = messages_count - 1 WHERE id = OLD.chat_room_id;
      END
    SQL
    execute <<~SQL
      CREATE TRIGGER chat_messages_after_move AFTER UPDATE OF chat_room_id ON chat_messages BEGIN
        UPDATE chat_rooms SET messages_count = messages_count - 1 WHERE id = OLD.chat_room_id; UPDATE chat_rooms SET messages_count = messages_count + 1 WHERE id = NEW.chat_room_id;
      END
    SQL
  RUBY
}.freeze
# 심은 버그: 메시지를 다른 방으로 옮길 때 떠난 방의 수를 줄이지 않는 트리거.
COUNTED_ROOMS_MOVE_FORGETS = {
  file: "db/schema.rb",
  change: ["UPDATE chat_rooms SET messages_count = messages_count - 1 WHERE id = OLD.chat_room_id; UPDATE chat_rooms SET messages_count = messages_count + 1 WHERE id = NEW.chat_room_id;",
           "UPDATE chat_rooms SET messages_count = messages_count + 1 WHERE id = NEW.chat_room_id;"]
}.freeze
# 장부의 금액이 바뀔 때마다 트리거가 기록을 남기고, 기록의 시각은 데이터베이스가 제 시계로 채운다(DEFAULT CURRENT_TIMESTAMP).
AUDITED_LEDGERS = {
  add: {
    "app/models/ledger.rb" => <<~RUBY,
      # A ledger. Every change of its amount is noted by a trigger of the database (see db/schema.rb).
      class Ledger < ApplicationRecord
        has_many :ledger_notes
      end
    RUBY
    "app/models/ledger_note.rb" => <<~RUBY
      class LedgerNote < ApplicationRecord
        belongs_to :ledger
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "ledgers", force: :cascade do |t|
      t.integer "amount", default: 0, null: false
    end

    create_table "ledger_notes", force: :cascade do |t|
      t.integer "ledger_id", null: false
      t.integer "amount", null: false
      t.datetime "at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    end

    execute <<~SQL
      CREATE TRIGGER ledgers_after_update AFTER UPDATE OF amount ON ledgers BEGIN
        INSERT INTO ledger_notes (ledger_id, amount) VALUES (NEW.id, NEW.amount);
      END
    SQL
  RUBY
}.freeze
# 글과, 글을 낱말로 찾아 주는 전문 검색 색인(fts5). 색인은 앱의 코드가 글을 저장하고 지울 때마다 고친다(fizzy가 이렇게 한다).
INDEXED_PAGES = {
  add: {
    "app/models/page.rb" => <<~RUBY
      # A page, and the full-text index that finds it by its words. This code keeps
      # the index: after every save and after every destroy.
      class Page < ApplicationRecord
        after_save :index
        after_destroy :unindex

        def self.search(words)
          where("id IN (SELECT rowid FROM page_index WHERE page_index MATCH ?)", words)
        end

        # Lets the index tidy itself up (it merges the pieces it was written in).
        # Changes nothing that a search can see.
        def self.tidy
          connection.execute("INSERT INTO page_index (page_index) VALUES ('optimize')")
        end

        # In how many pieces the index happens to be written just now.
        def self.pieces
          connection.select_value("SELECT count(*) FROM page_index_data")
        end

        private
          def index
            unindex
            self.class.connection.execute("INSERT INTO page_index (rowid, body) VALUES (\#{id.to_i}, \#{self.class.connection.quote(body)})")
          end

          def unindex
            self.class.connection.execute("DELETE FROM page_index WHERE rowid = \#{id.to_i}")
          end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "pages", force: :cascade do |t|
      t.string "body", null: false
    end

    create_virtual_table "page_index", "fts5", ["body"]
  RUBY
}.freeze
# 심은 버그: 글을 처음 쓸 때만 색인하고, 고쳐 쓸 때는 색인을 고치지 않는다.
INDEXED_PAGES_ONLY_ONCE = { file: "app/models/page.rb", change: ["after_save :index", "after_create :index"] }.freeze
# 알림. 때(due)는 글로 적는다: 시각("2027-01-01 09:00:00")이거나, 곧바로 알릴 것이면 낱말 "now". 때가 됐는지는 SQLite의 날짜 함수로 가린다.
DUE_REMINDERS = {
  add: {
    "app/models/reminder.rb" => <<~RUBY
      # A reminder. +due+ holds a time as text ("2027-01-01 09:00:00") - or the
      # word "now", for one that is to go out at once.
      class Reminder < ApplicationRecord
        # The reminders that are due (within the next five seconds).
        def self.due
          where("datetime(due) <= datetime(?)", 5.seconds.from_now.utc.strftime("%F %T"))
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "reminders", force: :cascade do |t|
      t.string "due", null: false
    end
  RUBY
}.freeze
# 폴더의 id는 만든 시각을 앞에 담은 UUID(uuid_v7)다. 표에는 16바이트로 적고(blob), 앱에는 32글자로 내준다. 손님은 폴더마다
# 한 번만 적는다(버그 없음).
KEYED_FOLDERS = {
  add: {
    "app/models/hex_key.rb" => <<~RUBY,
      # A key that is kept as sixteen bytes and handed out as thirty-two hex digits.
      class HexKey < ActiveRecord::Type::Binary
        def serialize(value)
          value && super([value].pack("H*"))
        end

        def deserialize(value)
          value && value.to_s.unpack1("H*")
        end
      end
    RUBY
    "app/models/folder.rb" => <<~RUBY,
      # A folder. Its id is a UUID that begins with the time it was made at.
      class Folder < ApplicationRecord
        attribute :id, HexKey.new
        has_many :guests, class_name: "FolderGuest"
        before_create { self.id ||= SecureRandom.uuid_v7.delete("-") }

        # Lets +name+ in. Somebody who is in already is not written down again.
        def invite!(name)
          guests.find_or_create_by!(name: name)
        end
      end
    RUBY
    "app/models/folder_guest.rb" => <<~RUBY
      # Somebody who may look into a folder.
      class FolderGuest < ApplicationRecord
        attribute :folder_id, HexKey.new
        belongs_to :folder
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "folders", id: :binary, force: :cascade do |t|
      t.string "name", null: false
    end

    create_table "folder_guests", force: :cascade do |t|
      t.binary "folder_id", null: false
      t.string "name", null: false
    end
  RUBY
}.freeze
# 내용을 암호화해 적는 쪽지(Active Record 암호화). 암호문에는 쓸 때마다 새로 뽑는 무작위 값(iv)이 들어 있다. 잠근 쪽지는 고쳐 쓸 수 없다.
SEALED_NOTES = {
  add: {
    "app/models/sealed_note.rb" => <<~RUBY
      # A note whose body is written encrypted. A locked note stays as it is.
      class SealedNote < ApplicationRecord
        encrypts :body

        def lock!
          update!(locked: true)
        end

        def rewrite!(body)
          return if locked?

          update!(body: body)
        end
      end
    RUBY
  },
  keys: {
    file: "config/environments/test.rb",
    change: ["  config.active_support.deprecation = :stderr\n", <<~RUBY.gsub(/^(?=.)/, "  ")]
      config.active_support.deprecation = :stderr
      config.active_record.encryption.primary_key = "a-primary-key-for-the-tests-of-this-app"
      config.active_record.encryption.deterministic_key = "a-deterministic-key-for-the-tests-of-it"
      config.active_record.encryption.key_derivation_salt = "a-salt-for-the-tests-of-this-app-000000"
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "sealed_notes", force: :cascade do |t|
      t.text "body", null: false
      t.boolean "locked", default: false, null: false
    end
  RUBY
}.freeze
# 심은 버그: 잠겼는지 보지 않고 고쳐 쓴다.
SEALED_NOTES_UNLOCKED = { file: "app/models/sealed_note.rb", change: ["    return if locked?\n\n", "    # BUG: a locked note is rewritten as well\n"] }.freeze
# 글의 id는 uuid_v7이고, 글을 올린 시각은 그 id에서 읽는다(시각을 적는 열이 따로 없다). 닫은 방에는 글을 올리지 않는다(버그 없음).
STAMPED_CHAT = {
  add: {
    "app/models/chat_message.rb" => <<~RUBY,
      # A message. Its id is a UUID that begins with the time it was made at, and
      # that is where the time it was sent at is read from: no column keeps it.
      class ChatMessage < ApplicationRecord
        belongs_to :chat_room
        before_create { self.id = SecureRandom.uuid_v7 }

        def sent_at
          Time.at(id.delete("-").first(12).to_i(16) / 1000r).utc
        end
      end
    RUBY
    "app/models/chat_room.rb" => <<~RUBY
      # A room. Once it is closed, nothing more is posted in it.
      class ChatRoom < ApplicationRecord
        has_many :chat_messages

        def close!
          update!(closed_at: Time.current) if closed_at.nil?
        end

        def post!(body)
          return if closed_at

          chat_messages.create!(body: body)
        end

        # What somebody who came in at joined_at may read: what was written since.
        def readable
          chat_messages.select { |message| message.sent_at >= joined_at }
        end

        # In how many different seconds the messages were sent.
        def bursts
          chat_messages.map { |message| message.sent_at.to_i }.uniq.size
        end

        # How many messages came on the heels of another: after it, and less than
        # a second after it.
        def hasty
          times = chat_messages.map(&:sent_at)
          times.count { |time| times.any? { |other| other < time && time - other < 1 } }
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "chat_rooms", force: :cascade do |t|
      t.datetime "closed_at"
      t.datetime "joined_at"
    end

    create_table "chat_messages", id: :string, force: :cascade do |t|
      t.integer "chat_room_id", null: false
      t.string "body"
    end
  RUBY
}.freeze
# 심은 버그: 방이 닫혔는지 보지 않고 글을 올린다.
STAMPED_CHAT_OPEN = { file: "app/models/chat_room.rb", change: ["    return if closed_at\n\n", "    # BUG: nobody looks whether the room is closed\n"] }.freeze
# 소포의 번호가 uuid_v7의 앞 열두 자리(밀리초)다: 같은 밀리초에 접수한 둘은 한 소포가 된다.
STAMPED_PARCELS = {
  add: {
    "app/models/parcel.rb" => <<~RUBY
      # A parcel. Its reference is the time part of a UUID that begins with the
      # time it was made at: twelve hex digits, another one every millisecond.
      class Parcel < ApplicationRecord
        before_create { self.id = SecureRandom.uuid }

        def self.register!
          find_or_create_by!(reference: SecureRandom.uuid_v7.delete("-").first(12))
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "parcels", id: :string, force: :cascade do |t|
      t.string "reference", null: false
    end
  RUBY
}.freeze
# 쪽지의 id는 uuid_v7이고, 앱은 id의 순서로 쪽지를 늘어놓는다(쓴 순서라고 믿고). 쪽지는 요청으로 쓴다.
JOTTINGS = {
  add: {
    "app/models/jotting.rb" => <<~RUBY,
      # A jotting. Its id is a UUID that begins with the time it was made at:
      # sorting by id is meant to be sorting by when a jotting was written.
      class Jotting < ApplicationRecord
        before_create { self.id = SecureRandom.uuid_v7 }
        scope :timeline, -> { order(:id) }

        def self.write!
          create!(number: count + 1)
        end
      end
    RUBY
    "app/controllers/jottings_controller.rb" => <<~RUBY
      class JottingsController < ApplicationController
        def create
          Jotting.write!
          head :created
        end
      end
    RUBY
  },
  route: {
    file: "config/routes.rb",
    change: ["  resources :transfers, only: :create\n", "  resources :transfers, only: :create\n  resources :jottings, only: :create\n"]
  },
  tables: tables.(<<~RUBY)
    create_table "jottings", id: :string, force: :cascade do |t|
      t.integer "number", null: false
    end
  RUBY
}.freeze
# 손님을 들이는 일을 나중에 도는 작업에 맡기는 앱. 작업은 폴더(레코드)를 받는다: 큐에는 폴더의 id가 든 주소(GlobalID)가 적힌다.
KEYED_FOLDERS_LATER = {
  "app/jobs/folder_invite_job.rb" => <<~RUBY
    # Lets somebody into a folder, later.
    class FolderInviteJob < ApplicationJob
      def perform(folder, name)
        folder.invite!(name)
      end
    end
  RUBY
}.freeze
# 앱이 "id가 가장 큰 폴더가 가장 나중에 만든 폴더"라고 믿는다(uuid_v7을 쓰는 까닭이 그것이다).
KEYED_FOLDERS_NEWEST = {
  file: "app/models/folder.rb",
  change: ["  # Lets +name+ in.", "  # The folder made last: an id begins with the time it was made at.\n  def self.newest\n    order(:id).last\n  end\n\n  # Lets +name+ in."]
}.freeze
# 심은 버그: 이미 들어와 있는 손님을 또 적는다.
KEYED_FOLDERS_TWICE = {
  file: "app/models/folder.rb",
  change: ["guests.find_or_create_by!(name: name)", "guests.create!(name: name) # BUG: written down again if already in"]
}.freeze
# 방문을 알리고(Rails.event, 8.1부터) 앱의 구독자가 그 이벤트에 찍힌 시각을 방문을 적은 시각과 견줘 두는 앱. 리포터가 없는
# Rails(8.0)에서는 알리지도 견주지도 않는다. 이벤트에 찍히는 시각은 운영체제의 것이고, 방문을 적은 뒤에 찍힌다(버그 없음).
STAMPED_VISITS = {
  add: {
    "app/models/visit.rb" => <<~RUBY,
      # A visit to a page. The app announces it (Rails.event, from Rails 8.1 on), and
      # a subscriber of its own checks the time the reporter stamped the event with
      # against the time the visit was written down at.
      class Visit < ApplicationRecord
        def self.record!(page)
          visit = create!(page: page, seen_at: Time.current)
          Rails.event.notify("visit.recorded", id: visit.id) if Rails.respond_to?(:event)
          visit
        end
      end
    RUBY
    "config/initializers/visit_stamps.rb" => <<~RUBY
      # Marks a visit as announced - and as announced early, if the announcement is
      # stamped with a time before the visit's own.
      class VisitStamper
        def emit(event)
          return unless event[:name] == "visit.recorded"

          visit = Visit.find(event[:payload][:id])
          visit.update!(announced: true, early: Time.at(0, event[:timestamp], :nanosecond) < visit.seen_at)
        end
      end

      Rails.application.config.after_initialize { Rails.event.subscribe(VisitStamper.new) if Rails.respond_to?(:event) }
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "visits", force: :cascade do |t|
      t.string "page", null: false
      t.datetime "seen_at", null: false
      t.boolean "announced", default: false, null: false
      t.boolean "early", default: false, null: false
    end
  RUBY
}.freeze
# 토큰의 내용으로 링크를 나눠 담는 앱(샤드 번호 = 토큰의 글자들을 더한 값을 251로 나눈 나머지). 링크는 한 번만 열린다(버그 없음).
SHARDED_LINKS = {
  add: {
    "app/models/share_link.rb" => <<~RUBY
      # A link that opens a document once. Links are spread over shards by what their token says.
      class ShareLink < ApplicationRecord
        has_secure_token
        before_create { self.shard = token.sum % 251 }

        def self.open!(token)
          link = find_by!(token: token)
          link.update!(uses: link.uses + 1) if link.uses.zero?
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "share_links", force: :cascade do |t|
      t.string "token", null: false
      t.integer "uses", default: 0, null: false
      t.integer "shard"
    end
  RUBY
}.freeze
# 링크는 두 저장소 가운데 하나에 놓인다. 어느 쪽인지는 토큰의 글자들이 정하고, 저장소의 긴 이름이 행에 적힌다.
STORED_LINKS = {
  add: {
    "app/models/share_link.rb" => <<~RUBY
      # A link that opens a document once. Each link lives in one of two stores, by what its token says.
      class ShareLink < ApplicationRecord
        has_secure_token
        before_create { self.store = token.sum.even? ? "eu-west-storage-cluster-a" : "us-east-storage-cluster-b" }

        def self.open!(token)
          link = find_by!(token: token)
          link.update!(uses: link.uses + 1) if link.uses.zero?
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "share_links", force: :cascade do |t|
      t.string "token", null: false
      t.integer "uses", default: 0, null: false
      t.string "store"
    end
  RUBY
}.freeze
# 링크를 만들면 미리보기를 가져오는 작업이 큐에 들어간다. 작업은 링크의 토큰을 받는다.
PREVIEWED_LINKS = {
  add: {
    "app/models/share_link.rb" => <<~RUBY,
      # A link that opens a document once. A preview of the document is fetched later, by a job that is told the token.
      class ShareLink < ApplicationRecord
        has_secure_token
        after_create_commit { PreviewJob.perform_later(token) }

        def self.open!(token)
          link = find_by!(token: token)
          link.update!(uses: link.uses + 1) if link.uses.zero?
        end
      end
    RUBY
    "app/jobs/preview_job.rb" => <<~RUBY
      class PreviewJob < ApplicationJob
        def perform(token)
          link = ShareLink.find_by!(token: token)
          link.update!(previewed: true)
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "share_links", force: :cascade do |t|
      t.string "token", null: false
      t.integer "uses", default: 0, null: false
      t.boolean "previewed", default: false, null: false
    end
  RUBY
}.freeze
PREVIEW_COUNTED = {
  file: "app/jobs/preview_job.rb",
  change: ["    link.update!(previewed: true)\n",
           "    link.update!(previewed: true, uses: link.uses + 1) # BUG: fetching the preview is counted as opening the link\n"]
}.freeze
# 짧은 코드(16진수 여섯 자리)로 쓰는 초대. 한 번만 쓰인다(버그 없음).
SHORT_CODES = {
  add: {
    "app/models/invite.rb" => <<~RUBY
      # An invitation is redeemed with a short code.
      class Invite < ApplicationRecord
        before_create { self.code = SecureRandom.hex(3) }

        def self.redeem!(code)
          invite = find_by!(code: code)
          invite.update!(uses: invite.uses + 1) if invite.uses.zero?
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "invites", force: :cascade do |t|
      t.string "code", null: false
      t.integer "uses", default: 0, null: false
    end
  RUBY
}.freeze
# 같은 초대인데 코드를 다르게 만드는 앱들: 코드를 만드는 한 줄만 다르다.
invites_with = lambda do |code|
  { "app/models/invite.rb" => SHORT_CODES[:add].fetch("app/models/invite.rb").sub("SecureRandom.hex(3)", code).tap { |text| raise "no change" unless text.include?(code) } }
end
# 주소 끝에 붙은 여섯 글자(대소문자와 숫자): 주소의 글자는 값이 아니다.
CODE_IN_A_PATH = invites_with.('"/join/#{SecureRandom.base58(6)}"')
# 낱말에 붙여 쓴 여섯 글자(소문자와 숫자): 낱말은 값이 아니다.
CODE_AFTER_A_WORD = invites_with.('"guest#{SecureRandom.base36(6)}"')
# 16진수 열두 자리: 받는 길이의 맨 아래다. 두 값의 첫 자리나 끝자리가 우연히 같으면(여덟 번에 한 번) 달라진 부분은 열한 자리다.
CODE_OF_TWELVE_DIGITS = invites_with.('SecureRandom.hex(6)')
# 긴 무작위 값에서 잘라 쓴 코드: 받은 바이트는 넉넉하지만, 적힌 값에서 실행마다 달라지는 글자는 여섯뿐이다.
CODE_CUT_FROM_A_LONG_ONE = invites_with.('SecureRandom.hex[0, 6]')
CODE_CUT_AFTER_A_WORD = invites_with.('"guest#{SecureRandom.base36(24)[0, 6]}"')
# 바우처: 코드로 한 번 쓴다. 코드는 내줄 때만 알려 주고, 적어 두는 것은 그 다이제스트뿐이다. 코드는 16진수 네 자리(65,536가지)다:
# 적힌 값(다이제스트 64글자)은 실행마다 통째로 달라지고 길지만, 담긴 것은 두 바이트다.
# (두 자리로 하지 않은 까닭: 탐색이 내는 석 장 가운데 둘이 겹치는 일이 백 번에 한 번쯤 일어나, 그때는 탐색이 그 겹침을 직접 보고
# "다시 실행하니 재현되지 않았다"는 다른 모름으로 끝난다. 네 자리면 그런 일은 2만 번에 한 번이다.)
VOUCHERS = {
  add: {
    "app/models/voucher.rb" => <<~RUBY
      # A voucher is used once, by its code. The code is told when the voucher is
      # issued; what is kept of it is a digest.
      class Voucher < ApplicationRecord
        def self.issue!
          code = SecureRandom.hex(2)
          create!(code: Digest::SHA256.hexdigest(code))
          code
        end

        def self.redeem!(code)
          find_by!(code: Digest::SHA256.hexdigest(code)).increment!(:uses)
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "vouchers", force: :cascade do |t|
      t.string "code", null: false
      t.string "salt"
      t.integer "uses", default: 0, null: false
    end
  RUBY
}.freeze
# 같은 바우처인데 코드를 다르게 만들거나 다르게 적는 앱들.
vouchers_with = lambda do |*changes|
  text = VOUCHERS[:add].fetch("app/models/voucher.rb")
  changes.each do |from, to|
    raise "no change: #{from}" unless text.include?(from)

    text = text.sub(from) { to }
  end
  { "app/models/voucher.rb" => text }
end
kept_as_it_is = [["create!(code: Digest::SHA256.hexdigest(code))", "create!(code: code)"], ["find_by!(code: Digest::SHA256.hexdigest(code))", "find_by!(code: code)"]]
# 코드를 정해진 키로 암호화해 적는다(Active Record 암호화, deterministic: 같은 코드는 같은 암호문이 된다).
VOUCHERS_SEALED = vouchers_with.(["class Voucher < ApplicationRecord\n", "class Voucher < ApplicationRecord\n  encrypts :code, deterministic: true\n\n"], *kept_as_it_is)
# 솔트를 쳐서 다이제스트를 적는다: 적힌 값은 서로 겹치지 않지만, 그 속의 코드는 65,536가지 가운데 하나다.
VOUCHERS_SALTED = vouchers_with.(
  ["create!(code: Digest::SHA256.hexdigest(code))", "salt = SecureRandom.hex(16)\n    create!(salt: salt, code: Digest::SHA256.hexdigest(salt + code))"],
  ["find_by!(code: Digest::SHA256.hexdigest(code)).increment!(:uses)",
   "all.find { |voucher| voucher.code == Digest::SHA256.hexdigest(voucher.salt + code) }.increment!(:uses)"]
)
# 코드를 날짜 뒤에 붙여 그대로 적는다: 16진수의 글자로만 된 열두 글자(받는 길이)이지만 받은 무작위 바이트는 둘이다.
VOUCHERS_DATED = vouchers_with.(["code = SecureRandom.hex(2)", 'code = "#{Date.current.strftime("%Y%m%d")}#{SecureRandom.hex(2)}"'], *kept_as_it_is)
# 그 네 글자를 긴 무작위 값에서 잘라 쓴다: 받은 바이트는 넉넉하다. 적힌 값에서 실행마다 달라지는 글자가 넷뿐이라는 것으로 알아본다.
VOUCHERS_DATED_AND_CUT = vouchers_with.(["code = SecureRandom.hex(2)", 'code = "#{Date.current.strftime("%Y%m%d")}#{SecureRandom.hex[0, 4]}"'], *kept_as_it_is)
# 버그가 없는 앱들: 코드가 길다 / 긴 코드 말고 한 바이트를 더 받지만 어디에도 남기지 않는다 / 한 바이트씩 여섯 번 받아 한 코드로 잇는다.
VOUCHERS_LONG = vouchers_with.(["code = SecureRandom.hex(2)", "code = SecureRandom.hex(16)"])
VOUCHERS_SPARE = vouchers_with.(["code = SecureRandom.hex(2)", "SecureRandom.hex(1) # (asked for and never kept)\n    code = SecureRandom.hex(16)"])
VOUCHERS_IN_SIX = vouchers_with.(["code = SecureRandom.hex(2)", 'code = Array.new(6) { SecureRandom.hex(1) }.join("-")'])
# 바우처를 요청으로 낸다: 같은 걸음에서 Rails도 무작위 바이트를 받는다(요청의 id).
VOUCHERS_BY_REQUEST = {
  add: {
    "app/controllers/vouchers_controller.rb" => <<~RUBY
      class VouchersController < ApplicationController
        def create
          Voucher.redeem!(Voucher.issue!)
          head :created
        end
      end
    RUBY
  },
  route: {
    file: "config/routes.rb",
    change: ["  resources :transfers, only: :create\n", "  resources :transfers, only: :create\n  resources :vouchers, only: :create\n"]
  }
}.freeze
# 비밀번호로 들어오는 회원. Rails는 비밀번호의 다이제스트를 솔트와 함께 적어 둔다(has_secure_password, bcrypt).
MEMBERS = {
  add: {
    "app/models/member.rb" => <<~RUBY
      # A member signs in with a password. Rails keeps a salted digest of it.
      class Member < ApplicationRecord
        has_secure_password

        # true if the password was right; the visit is counted.
        def self.sign_in!(email, password)
          member = find_by(email: email)
          return false unless member&.authenticate(password)

          member.increment!(:visits)
          true
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "members", force: :cascade do |t|
      t.string "email", null: false
      t.string "password_digest", null: false
      t.integer "visits", default: 0, null: false
    end
  RUBY
}.freeze
VISIT_COUNTED_EARLY = {
  file: "app/models/member.rb",
  change: ["    return false unless member&.authenticate(password)\n\n    member.increment!(:visits)\n    true\n",
           "    return false unless member\n\n    member.increment!(:visits) # BUG: counted before the password is checked\n" \
           "    member.authenticate(password) ? true : false\n"]
}.freeze
# 위의 두 버그를 고친 것.
DRAWN_IDS_SOUND = [
  { file: "app/models/invoice.rb", change: ["    update!(amount: amount - 60)\n", "    update!(amount: amount - 60) if amount >= 60\n"] },
  { file: "app/models/share_link.rb",
    change: ["    link.update!(uses: link.uses + 1)\n", "    link.update!(uses: link.uses + 1) if link.uses.zero?\n"] }
].freeze
SERVERS = {
  add: { "app/models/server.rb" => "# An app server a request can land on. One of them runs the new release.\nclass Server < ApplicationRecord\nend\n" },
  tables: tables.(<<~RUBY)
    create_table "servers", force: :cascade do |t|
      t.string "name", null: false
      t.boolean "canary", default: false, null: false
    end
  RUBY
}.freeze
PROMOTION = {
  "app/models/promotion.rb" => <<~RUBY
    # Issues coupons that run for six calendar months from the moment they are issued.
    module Promotion
      # Six months later, at the same time of day where the coupon was issued.
      def self.issue!(code, at:)
        Coupon.create!(code: code, max_uses: 1, expires_at: at + 6.months)
      end

      # BUG: does the arithmetic in UTC, so the end is an hour off whenever
      # daylight saving time begins or ends within the six months.
      def self.issue_in_utc!(code, at:)
        Coupon.create!(code: code, max_uses: 1, expires_at: at.getutc + 6.months)
      end
    end
  RUBY
}.freeze
RELATIVE_HELPER_PROOF = <<~RUBY
  require_relative "../test_helper" # 테스트 파일에서 하던 대로

  class RelativeHelperProof < Proven::Proof
    setup do
      Account.create!(user: User.create!(name: "alice"), balance: 2)
    end

    action :withdraw, account: Account do |account:|
      Withdraw.call(account: account, amount: 1)
    rescue Withdraw::Rejected
      # 거절해도 된다
    end

    always "잔액은 음수가 되지 않는다" do
      Account.where("balance < 0").none?
    end
  end
RUBY

# 부팅할 때 시계를 쥐어 두는 앱: config.x.now = Time.method(:now). 이용권은 5초 동안, 한 번만 쓸 수 있다.
# 부팅하는 동안 시계의 문에는 Proven이 듣는 메서드가 걸려 있어서, 앱이 쥐는 것은 그 메서드다.
HELD_CLOCK = {
  add: {
    "config/initializers/clock.rb" => <<~RUBY,
      # The clock is handed to whoever needs one (a test hands over a clock of its own).
      Rails.application.config.x.now = Time.method(:now)
    RUBY
    "app/models/voucher.rb" => <<~RUBY
      # A voucher is good for five seconds and for one use.
      class Voucher < ApplicationRecord
        NOW = Rails.application.config.x.now

        def self.issue! = create!(expires_at: 5.seconds.from_now)

        # (Asked of the clock that was handed over, so that a test can say what time it is.)
        def expired? = expires_at <= NOW.call

        # false if it could not be used. (Nothing that goes wrong here may reach the customer.)
        def use!
          return false if expired? || uses.positive?

          increment!(:uses)
          true
        rescue StandardError
          false
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "vouchers", force: :cascade do |t|
      t.datetime "expires_at", null: false
      t.integer "uses", default: 0, null: false
    end
  RUBY
}.freeze
# 쓴 이용권을 또 쓸 수 있는 버그.
USED_TWICE = { file: "app/models/voucher.rb", change: ["return false if expired? || uses.positive?", "return false if expired?"] }.freeze
# 시계를 감싸는 gem을 부팅할 때 읽는 앱. Timecop은 읽히는 날 Time.now·Time.new·Date.today·DateTime.now에 제 메서드를 얹고
# 그 밑의 것을 다른 이름으로 쥐어 둔다. (파일 이름이 앞서므로 위의 config.x.now가 쥐는 것은 Timecop의 메서드다.)
TIMECOP_AT_BOOT = { "config/initializers/a_timecop.rb" => %(require "timecop"\n) }.freeze
# Time을 상속한 클래스로 지금을 묻는 앱. 발급은 Stamp.now로, 만료는 제 initialize를 거치는 Stamp.new로 본다.
# Ruby는 Stamp.now에 Stamp를 돌려주고, Stamp.new는 Stamp#initialize를 거쳐 Time#initialize에서 지금 시각으로 채워진다.
HEIR_CLOCK = {
  add: {
    "app/models/stamp.rb" => <<~RUBY,
      # A moment, and who asked for it.
      class Stamp < Time
        attr_reader :asker

        def initialize(*arguments, asker: nil, **options)
          super(*arguments, **options)
          @asker = asker
        end

        def past?(deadline) = self >= deadline
      end
    RUBY
    "app/models/voucher.rb" => <<~RUBY
      # A voucher is good for five seconds and for one use.
      class Voucher < ApplicationRecord
        def self.issue! = create!(expires_at: Stamp.now + 5)

        def expired? = Stamp.new(asker: self).past?(expires_at)

        # false if it could not be used. (Nothing that goes wrong here may reach the customer.)
        def use!
          return false if expired? || uses.positive?

          increment!(:uses)
          true
        rescue StandardError
          false
        end
      end
    RUBY
  },
  tables: HELD_CLOCK[:tables]
}.freeze

# ---- 일곱 번째 검토(앱의 프로세스에 거는 것)의 앱들 ------------------------------------------------
# 이용권(5초 동안, 한 번만). 시계는 평범하게 Time.current로 본다.
PLAIN_VOUCHERS = {
  add: {
    "app/models/voucher.rb" => <<~RUBY
      # A voucher is good for five seconds and for one use.
      class Voucher < ApplicationRecord
        def self.issue! = create!(expires_at: 5.seconds.from_now)

        def expired? = expires_at <= Time.current

        # true if it was used now.
        def use!
          return false if expired? || uses.positive?

          increment!(:uses)
          true
        end
      end
    RUBY
  },
  tables: HELD_CLOCK[:tables]
}.freeze
# 늦게 온 시도를 '쓴 것'으로 세는 버그.
LATE_ATTEMPT_COUNTED = {
  file: "app/models/voucher.rb",
  change: [
    "    return false if expired? || uses.positive?\n",
    "    if expired?\n      increment!(:uses) # BUG: a late attempt was meant to be logged, and is counted as a use\n      return false\n    end\n" \
    "    return false if uses.positive?\n"
  ]
}.freeze
# 출금마다 수수료 1을 걷는 앱. 걷는 일은 부팅할 때 띄워 둔 스레드가 뒤에서 한다 - 돈이 남아 있는지 보지 않고(버그).
FEE_COLLECTOR = {
  "app/services/pay_out.rb" => <<~RUBY,
    # Pays money out of an account if it is there. The fee is collected in the background.
    class PayOut
      def self.call(account:, amount:)
        account.with_lock do
          return false if account.balance < amount

          account.update!(balance: account.balance - amount)
        end
        FeeCollector.charge(account.id, 1)
        true
      end
    end
  RUBY
  "config/initializers/fee_collector.rb" => <<~RUBY
    # A flat fee of 1 is taken for every payout, off the request path: a payout puts its
    # fee on a queue, and one background thread - started with the app - collects them.
    module FeeCollector
      FEES = Queue.new

      def self.charge(account_id, amount) = FEES << [account_id, amount]

      Thread.new do
        loop do
          account_id, amount = FEES.pop
          Rails.application.executor.wrap do
            # BUG: nobody checks that the money is still there.
            Account.where(id: account_id).update_all(["balance = balance - ?", amount])
          end
        end
      end
    end
  RUBY
}.freeze
# 한 초에 둘까지만 쓸 수 있는 메모. 이 앱에서 '지금'은 언제나 초 단위다: 앱이 Time.now에 제 것을 얹어 초 아래를 버린다.
NOTES_APP = {
  add: {
    "app/models/note.rb" => <<~RUBY
      class Note < ApplicationRecord
        class TooFast < StandardError; end

        # At most two notes in one second. ("now" is a whole second in this app.)
        def self.write!(body)
          now = Time.now
          raise TooFast if where(written_at: now).count >= 2

          create!(body: body, written_at: now)
        end

        # The note that was written last.
        def self.latest = order(written_at: :desc).first
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "notes", force: :cascade do |t|
      t.string "body", null: false
      t.datetime "written_at", null: false
    end
  RUBY
}.freeze
# 얹는 방법 둘: 별칭을 걸어 이어 붙이기(옛 방식), 모듈을 앞에 끼우기(prepend).
WHOLE_SECONDS_BY_ALIAS = {
  "config/initializers/whole_seconds.rb" => <<~RUBY
    # The ledger this app reports to keeps whole seconds, so every "now" in this app is a
    # whole second: the app's own wrapper around Time.now (the old alias chain).
    class << Time
      alias_method :now_with_fraction, :now

      def now(...) = now_with_fraction(...).floor
    end
  RUBY
}.freeze
WHOLE_SECONDS_BY_PREPEND = {
  "config/initializers/whole_seconds.rb" => <<~RUBY
    # Every "now" in this app is a whole second: a module in front of Time's own now.
    module WholeSeconds
      def now(...) = super.floor
    end
    Time.singleton_class.prepend(WholeSeconds)
  RUBY
}.freeze
# '올해'를 클래스 본문에서 읽는 책(OFF_THE_CLOCK의 것)인데, 부팅할 때 쥐어 둔 시계로 읽는다.
HELD_YEAR = {
  "config/initializers/clock.rb" => HELD_CLOCK[:add].fetch("config/initializers/clock.rb"),
  "app/models/book.rb" => <<~RUBY
    # A book's year of publication lies between 1900 and this year.
    class Book < ApplicationRecord
      THIS_YEAR = Rails.application.config.x.now.call.year

      validates :published_year, inclusion: { in: 1900..THIS_YEAR }
    end
  RUBY
}.freeze
# 점수를 Ractor에서 계산하는 추첨. Ractor가 실패하면 첫 응모자가 당첨된다.
RAFFLE = {
  add: {
    "app/models/raffle.rb" => <<~RUBY
      # The winner is the entrant whose (slow to compute) score is highest; the scores are worked
      # out off the main Ractor, and if that fails for any reason the first entrant wins.
      class Raffle < ApplicationRecord
        def self.score(name) = name.sum % 7

        def draw!
          names = entrants.split(",").freeze
          best = Ractor.new(Ractor.make_shareable(names)) do |list|
            list.shuffle(random: Random.new(1)).max_by { |name| Raffle.score(name) }
          end.take
          update!(winner: best, drawn_by: "ractor")
        rescue Ractor::Error
          update!(winner: entrants.split(",").first, drawn_by: "fallback")
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "raffles", force: :cascade do |t|
      t.string "entrants", null: false
      t.string "winner"
      t.string "drawn_by"
    end
  RUBY
}.freeze
# 시간 제한(Timeout.timeout) 안에서 쉬는 두 가지: 느린 결제 대행사를 2초까지 기다리는 결제(버그가 있다), 결제가 오기를
# 2초까지 기다리는 자리 확정(올바르다).
TIME_LIMITS = {
  add: {
    "app/models/invoice.rb" => "class Invoice < ApplicationRecord\n  has_many :charges\nend\n",
    "app/models/charge.rb" => "class Charge < ApplicationRecord\n  belongs_to :invoice\nend\n",
    "app/services/gateway.rb" => <<~RUBY,
      # The payment provider's sandbox. Like the real sandbox, it answers slowly for amounts
      # that end in 7, so that an app can try out what it does when the provider is slow.
      class Gateway
        def self.charge(invoice)
          sleep 3 if invoice.amount % 10 == 7
          Charge.create!(invoice: invoice, amount: invoice.amount)
        end
      end
    RUBY
    "app/services/checkout.rb" => <<~RUBY,
      require "timeout"

      class Checkout
        # The provider gets two seconds.
        def self.pay(invoice)
          Timeout.timeout(2) { Gateway.charge(invoice) }
          invoice.update!(status: "paid")
        rescue Timeout::Error
          # BUG: "the provider usually finishes anyway" - but nothing was charged.
          invoice.update!(status: "paid")
        end
      end
    RUBY
    "app/models/hold.rb" => <<~RUBY
      require "timeout"

      # A seat is held for a minute, waiting to be paid for.
      class Hold < ApplicationRecord
        def self.take! = create!(expires_at: 60.seconds.from_now)

        def expired? = expires_at <= Time.current

        # Waits up to two seconds for the payment to arrive (it arrives from elsewhere).
        # An unpaid hold is given up only when its minute is over.
        def confirm!
          increment!(:attempts)
          Timeout.timeout(2) { sleep 1 until reload.paid? }
          update!(confirmed: true)
        rescue Timeout::Error
          destroy! if expired?
          false
        end
      end
    RUBY
  },
  tables: tables.(<<~RUBY)
    create_table "invoices", force: :cascade do |t|
      t.integer "amount", null: false
      t.string "status", default: "open", null: false
    end

    create_table "charges", force: :cascade do |t|
      t.integer "invoice_id", null: false
      t.integer "amount", null: false
    end

    create_table "holds", force: :cascade do |t|
      t.datetime "expires_at", null: false
      t.boolean "paid", default: false, null: false
      t.boolean "confirmed", default: false, null: false
      t.integer "attempts", default: 0, null: false
    end
  RUBY
}.freeze
# OFF_THE_CLOCK의 신호기(올바른 앱)인데, date 명령을 실행하는 길이 다르다(BEACON_ROAD).
BEACON_BY_ROAD = {
  "app/models/beacon.rb" => <<~'RUBY'
    require "pty"

    # A beacon shows that it is alive by writing down the time, which it asks of the date
    # command. Only the way the command is run differs (BEACON_ROAD).
    class Beacon < ApplicationRecord
      def self.system_time
        case ENV.fetch("BEACON_ROAD")
        when "open-pipe" then open("|date +%s", &:read).to_i
        when "io-read-pipe" then IO.read("|date +%s").to_i
        when "kernel-backtick" then Kernel.send(:`, "date +%s").to_i
        when "pty"
          seconds = nil
          PTY.spawn("date +%s") { |out, _in, pid| seconds = out.gets.to_i; Process.wait(pid) }
          seconds
        when "fork-exec"
          reader, writer = IO.pipe
          pid = fork { reader.close; $stdout.reopen(writer); exec("date", "+%s") }
          writer.close
          reader.read.to_i.tap { Process.wait(pid) }
        end
      end

      def beat! = update!(beat_at: Beacon.system_time)

      def alive? = beat_at.present? && beat_at > 2.seconds.ago.to_i

      def self.supervise! = find_each { |beacon| beacon.update!(restarts: beacon.restarts + 1) unless beacon.alive? }
    end
  RUBY
}.freeze
BEACON_ROADS = {
  "open-pipe" => ['open("|date +%s")', "앱이 다른 프로그램을 실행했습니다(date +%s — app/models/beacon.rb"],
  "io-read-pipe" => ['IO.read("|date +%s")', "앱이 다른 프로그램을 실행했습니다(date +%s — app/models/beacon.rb"],
  "kernel-backtick" => ['Kernel.send(:`, "date +%s")', "앱이 다른 프로그램을 실행했습니다(date +%s — app/models/beacon.rb"],
  "pty" => ['PTY.spawn("date +%s")', "앱이 다른 프로그램을 실행했습니다(date +%s — app/models/beacon.rb"],
  "fork-exec" => ['fork { exec("date", "+%s") }', "앱이 프로세스를 갈랐습니다(fork — app/models/beacon.rb"]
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
  # ---- 시계의 박자, 시계가 내주지 않은 값 ---------------------------------------------------
  {
    # 실제로는 문서를 만들고 한참 뒤에 고친다. 두 시각이 다른 밀리초에 있으면 고친 문서로 보고 지워 버린다.
    name: "고친 문서를 보관하면 지워 버리는 앱(고쳤는지는 밀리초까지의 시각으로 안다): 촘촘한 시계에서 안 보인다고 증명됐다고 하지 않고, " \
          "걸음 사이에 시간을 두고 실행해 실제로 깨지는 실행을 찾아낸다",
    changes: ARCHIVE, truth: ["archive_truth.rb", true],
    proofs: ["archive_proof.rb", "archive_flipped_proof.rb"], exit: 1,
    verdicts: {
      "보관해도 문서는 사라지지 않는다" => "refuted",
      "행동을 적은 순서가 달라도, 보관해도 문서는 사라지지 않는다" => "refuted"
    },
    says: ["걸음과 걸음 사이에 시간이 흐르게 한 실제 실행에서 찾았습니다", "걸음마다 그 앞에 시간을 두고 다시 실행해 재현했습니다"],
    reenact: "archive_trace.rb", only_here: true,
    refutes: ["보관해도 문서는 사라지지 않는다", "행동을 적은 순서가 달라도, 보관해도 문서는 사라지지 않는다"]
  },
  {
    name: "setup이 시계를 천 번쯤 읽는 세계(회원 300명): 걸음 사이가 벌어지면 깨지는 성질을 증명됐다고 하지 않고, 깨지는 실행을 찾아낸다",
    truth: ["crowded_walk_truth.rb", true],
    proofs: ["crowded_walk_proof.rb"], exit: 1,
    verdicts: { "고친 시각과 만든 시각은 같은 밀리초에 있다" => "refuted" },
    says: ["걸음과 걸음 사이에 시간이 흐르게 한 실제 실행에서 찾았습니다"],
    reenact: "crowded_walk_trace.rb", refutes: "고친 시각과 만든 시각은 같은 밀리초에 있다", only_here: true
  },
  {
    name: "같은 세계: 촘촘한 시계에서만 깨지는 성질을 반례라고 하지 않는다",
    truth: ["crowded_counterexample_truth.rb", false],
    proofs: ["crowded_counterexample_proof.rb"], exit: 2,
    verdicts: { "고친 문서의 고친 시각은 만든 시각과 다른 밀리초에 있다" => "unknown" }
  },
  {
    name: "문자열 열에 적은, 시각처럼 생긴 두 글자(같은 순간, 자릿수만 다름): 서로 다른 값으로 센다",
    proofs: ["label_proof.rb"], exit: 1, proved_ok: true,
    verdicts: { "제목은 두 번째 값이 되지 않는다" => "refuted" },
    reenact: "label_trace.rb", refutes: "제목은 두 번째 값이 되지 않는다", only_here: true
  },
  {
    name: "증명이 직접 적어 넣은, 1마이크로초 떨어진 두 시각: 순서가 같다고 한 상태로 합치지 않는다",
    proofs: ["small_fraction_proof.rb"], exit: 1, proved_ok: true,
    verdicts: { "기한은 두 번째 값이 되지 않는다" => "refuted" },
    reenact: "small_fraction_trace.rb", refutes: "기한은 두 번째 값이 되지 않는다", only_here: true
  },
  {
    name: "만든 시각의 마이크로초가 짝수인지에 따라 갈리는 앱: 시계를 읽은 횟수의 홀짝으로 증명도 반례도 내지 않는다",
    changes: VARIANT, truth: ["variant_truth.rb", true],
    proofs: ["variant_proof.rb", "variant_other_parity_proof.rb"], exit: 2,
    verdicts: {
      "문서는 언제나 A안에 배정된다" => "unknown",
      "시계를 한 번 덜 읽어도, 문서는 언제나 A안에 배정된다" => "unknown"
    }
  },
  {
    name: "운영체제의 시계를 직접 읽는 앱(Process.clock_gettime): travel이 움직이지 못한 시계로 낸 결과를 반례라고 하지 않는다",
    changes: REALTIME_COUPON, truth: ["realtime_coupon_truth.rb", false],
    proofs: ["realtime_coupon_proof.rb"], exit: 2,
    verdicts: { "행동 redeem 안의 단언은 언제나 통과한다" => "unknown" },
    says: ["운영체제의 시계를 직접 읽었습니다", "app/models/coupon.rb:17"]
  },
  # ---- 부팅할 때 읽은 데이터 -------------------------------------------------------------
  {
    # 테스트 환경이 클래스를 미리 다 읽으면(eager_load, 이 앱에서는 CI=1) 상수는 Proven이 테스트 DB를 비우기도 전에,
    # 거기 남아 있던 내용으로 채워진다. 어느 증명의 세계에도 없는 값이다.
    name: "클래스가 읽힐 때 관리자 목록을 상수에 담는 앱, 부팅하면서 클래스를 다 읽는 설정(CI=1): 부팅 중에 DB를 읽었다고 알리고 판정하지 않는다",
    # (실제 앱에는 클래스를 쓸 때 읽는 기본 설정에서 물어본다: 그 대본은 "관리자가 요청한 뒤 물러난다"이고, 미리 다 읽는 설정에서는
    # 상수가 부팅 때의 DB 내용이라 대본을 시작하기도 전에 정해져 있다.)
    changes: BOOT_READ, env: { "CI" => "1" }, truth: ["boot_read_truth.rb", true], truth_env: {},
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
    # 두 번째 증명에는 시간을 보내는 걸음이 없다. 걸음 앞에 1초를 두고 다시 걸으면 쿠키의 만료 시각이 1초 밀리는데,
    # 그것을 "앱이 다르게 동작했다"고 하면 안 된다.
    proofs: ["timeout_proof.rb", "timeout_plain_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "행동 list 안의 단언은 언제나 통과한다" => "proved", "로그인한 사람만 문서 목록을 받는다" => "proved" },
    says: ["걸음마다 그 앞에 1초를 두고도 한 번씩"], unsaid: ["1초만 지나도 다르게 동작합니다"]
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
  },
  # ---- 증명 파일을 읽는 동안, 그리고 프로세스에 남는 것 (검토 5) ----------------------------------
  {
    # User 클래스가 읽히는 것은 증명 파일이 그 이름을 부를 때다. 그때 상수에 담기는 값은 어느 증명의 세계에도 없다.
    # 예전에는 테스트 DB에 남아 있던 fixture(관리자 root)를 읽고 "증명됨"이라고 했다.
    name: "클래스가 읽힐 때 '관리자가 있는가'를 상수에 담는 앱, 테스트 DB에 fixture가 남아 있음: 증명 파일을 읽는 동안 DB를 읽었다고 알리고 판정하지 않는다",
    changes: ADMIN_APPOINTED, truth: ["class_body_truth.rb", true],
    seed: [%w[bin/rails db:schema:load], %w[bin/rails db:fixtures:load]],
    proofs: ["class_body_read_proof.rb"], exit: 2,
    verdicts: { "관리자가 없으면 배송된 주문도 없다" => "unknown" },
    says: ["을 읽는 동안", "app/models/user.rb:9"]
  },
  {
    name: "같은 앱, 테스트 DB가 비어 있음: 남아 있던 행이 있든 없든 판정이 같다",
    changes: ADMIN_APPOINTED,
    proofs: ["class_body_read_proof.rb"], exit: 2,
    verdicts: { "관리자가 없으면 배송된 주문도 없다" => "unknown" },
    says: ["을 읽는 동안", "app/models/user.rb:9"]
  },
  {
    # 예전에는 남아 있던 fixture의 root를 읽고, 올바르게 막는 앱에서 "반례"를 냈다.
    name: "클래스가 읽힐 때 'root 사용자가 있는가'를 상수에 담는 앱, 테스트 DB에 fixture(root)가 남아 있음: 남아 있던 행으로 반례를 내지 않는다",
    changes: OLD_SYSTEM, truth: ["class_body_truth.rb", false],
    seed: [%w[bin/rails db:schema:load], %w[bin/rails db:fixtures:load]],
    proofs: ["class_body_read_proof.rb"], exit: 2,
    verdicts: { "관리자가 없으면 배송된 주문도 없다" => "unknown" },
    says: ["을 읽는 동안", "app/models/user.rb:9"]
  },
  {
    # 실제 앱에서(빈 캐시) 보너스를 받으면 13점이 된다. 지난 실행이 캐시 파일을 남겼으면(여기서는 바로 위의 실제 실행이 남긴다)
    # 보너스를 이미 받은 것으로 보여 아무 일도 일어나지 않는다. 예전에는 exist?를 듣지 못해 "증명됨"이라고 했다.
    name: "환영 보너스를 줬는지를 파일 캐시에 묻는 앱(Rails.cache.exist?), 지난 실행이 남긴 캐시가 있음: 캐시에 남은 값을 읽었다고 알리고 증명됐다고 하지 않는다",
    changes: WELCOME_BONUS, truth: ["bonus_truth.rb", true],
    proofs: ["bonus_proof.rb"], exit: 2,
    verdicts: { "포인트는 10점을 넘지 않는다" => "unknown" },
    says: ["ActiveSupport::Cache::FileStore", "welcome-bonus"]
  },
  {
    name: "같은 앱, 캐시가 비어 있음: 캐시가 있든 없든 판정이 같다",
    changes: WELCOME_BONUS, seed: [["bin/rails", "runner", "Rails.cache.clear"]],
    proofs: ["bonus_proof.rb"], exit: 2,
    verdicts: { "포인트는 10점을 넘지 않는다" => "unknown" },
    says: ["ActiveSupport::Cache::FileStore", "welcome-bonus"]
  },
  {
    # 남의 앱(once-campfire)에서 나온 것: test 환경의 Rails.cache는 이미 null_store인데 앱이 상수로 쥔 MemoryStore가 걸렸고,
    # 보고서는 "test 환경의 캐시 저장소가 :null_store이면 확인할 수 있습니다"라고 했다. 듣지 않는 조언이다.
    name: "앱이 따로 만든 캐시 저장소(Rails.cache가 아닌 MemoryStore)에 값을 두는 앱, 캐시와 상관없는 성질: 증명됐다고 하지 않고, 듣지 않는 조언(cache_store를 null_store로) 대신 그 저장소가 Rails.cache가 아니라고 알려 준다",
    changes: OWN_CACHE,
    proofs: ["own_cache_proof.rb"], exit: 2,
    verdicts: { "사용자에게는 이름이 있다" => "unknown" },
    says: ["ActiveSupport::Cache::MemoryStore", "welcome-bonus", "Rails.cache가 아니라(test 환경의 Rails.cache는 ActiveSupport::Cache::NullStore입니다)"],
    unsaid: ["캐시 저장소가 :null_store이면"]
  },
  {
    name: "부팅할 때 행을 읽지 않는 SQL만 실행하는 앱(SELECT sqlite_version()): 부팅 중에 DB를 읽었다고 하지 않고 증명한다",
    add: SQLITE_CHECK,
    proofs: ["test/proofs/session_proof.rb"], exit: 0, proved_ok: true, tally: { "proved" => 5 },
    unsaid: ["앱이 부팅하는 동안"]
  },
  {
    name: "Rails가 테스트 클래스를 로드할 때 준비를 하는 앱(on_load(:active_support_test_case): 모델을 로드하고 시계를 읽는다): " \
          "그 일을 증명 파일이 한 일로 듣지 않고, 한 번만 실행하고, 증명한다",
    add: TEST_HOOK.call("User.name"),
    proofs: ["test/proofs/prepared_proof.rb"], exit: 0, proved_ok: true, tally: { "proved" => 2 },
    unsaid: ["증명 파일을 읽는 동안", "앱이 부팅하는 동안", "운영체제의 시계"]
  },
  {
    name: "같은 앱, 그 준비가 표도 들여다본다(User.column_names), 테스트 DB는 만들어져 있다: 증명한다",
    add: TEST_HOOK.call("User.column_names.size"), prepare: [%w[bin/rails db:schema:load]],
    proofs: ["test/proofs/prepared_proof.rb"], exit: 0, proved_ok: true, tally: { "proved" => 2 },
    unsaid: ["증명 파일을 읽는 동안", "앱이 부팅하는 동안", "운영체제의 시계"]
  },
  {
    name: "같은 앱, 테스트 DB가 아직 없다: rails test가 그렇듯 시작하지 못하고, 무엇을 하면 되는지 말한다",
    add: TEST_HOOK.call("User.column_names.size"),
    proofs: ["test/proofs/prepared_proof.rb"], exit: 3, proved_ok: true,
    says: ["앱이 시작하면서 아직 없는 표를 읽었습니다", "Could not find table 'users'", "… config/initializers/test_support.rb:6",
           "bin/rails db:test:prepare를 실행한 뒤에 다시 실행해 주세요"],
    unsaid: ["증명됨", "반례"]
  },
  {
    name: "모델에 response라는 이름의 속성이 있는 앱(alias_attribute): nil인 것은 그 속성이므로, HTTP 응답 이야기를 꺼내지 않는다",
    changes: [{ file: "app/models/document.rb", change: [TITLE_VALIDATION, TITLE_VALIDATION + %(\n  alias_attribute :response, :body\n)] }],
    proofs: ["ticket_proof.rb"], exit: 2,
    verdicts: { "답변은 짧다" => "unknown" },
    says: ["NoMethodError", "ticket_proof.rb:13"], unsaid: ["요청을 보내지 않아서 response가 nil입니다"]
  },
  {
    # 탐색이 본 실행에서는 그 한 번이 뽑히지 않는 일이 대부분이다. 예전에는 열 번에 아홉 번 "증명됨"이라고 했다.
    name: "백 번에 한 번 다른 코드를 타는 앱(rand(100) < 1): 뽑힌 수에 달린 일을 증명됐다고 하지 않는다",
    changes: CANARY, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다", "app/services/withdraw.rb"]
  },
  {
    # 탐색은 한 프로세스에서 모든 걸음을 실행하므로, ship을 실행할 때는 앞서 실행한 explain_limit이 BulkRule을 이미 읽어 놓았다.
    # 실제 앱의 새 프로세스에서 첫 걸음이 ship이면 규칙이 아직 없다. 예전에는 행동을 적은 순서에 따라 "증명됨"과 "반례"가 갈렸다.
    name: "배송 규칙을 ShippingRule.subclasses로 찾는 앱(아직 읽히지 않은 규칙은 목록에 없다): 행동을 어느 순서로 적든, 새 프로세스의 첫 걸음에서 깨지는 실행을 찾아낸다",
    add: SHIPPING_RULES, changes: SHIPPING_RULES_CHECK, truth: ["bulk_truth.rb", true],
    proofs: ["bulk_proof.rb", "bulk_swapped_proof.rb"], exit: 1,
    verdicts: {
      "큰 주문은 배송되지 않는다" => "refuted",
      "행동을 적은 순서가 달라도, 큰 주문은 배송되지 않는다" => "refuted"
    },
    says: ["이 프로세스는 이 길에 쓰이는 것만 로드했습니다"],
    reenact: "bulk_trace.rb", only_here: true,
    refutes: ["큰 주문은 배송되지 않는다", "행동을 적은 순서가 달라도, 큰 주문은 배송되지 않는다"]
  },
  {
    # 예전에는 "닿을 수 있는 상태를 모두 확인했지만 한 번도 참이 되지 않았습니다 → 거짓"이라고 했다. 실제 앱에서는 배송까지 간다.
    name: "같은 앱, '주문이 배송까지 갈 수 있다': 한 프로세스의 탐색에서 참이 되지 않았다고 거짓이라 하지 않고, 실제 실행에서 증거를 찾는다",
    add: SHIPPING_RULES, changes: SHIPPING_RULES_CHECK,
    proofs: ["bulk_sometimes_proof.rb"], exit: 2, options: ["--max-seconds", "20"], proved_ok: true,
    verdicts: { "주문이 배송까지 간다" => "proved", "행동 explain_limit 안의 단언은 언제나 통과한다" => "unknown" },
    says: ["이 증거는 탐색이 아니라 실제 실행에서 찾았습니다"]
  },
  {
    # 무작위 값을 적는 행동 때문에 탐색은 곧 멈춘다. 그 뒤에 하는 실제 실행이 다섯 걸음까지는 가야 이 버그가 보인다.
    name: "무작위 링크를 적는 행동과, 그와 상관없는 결정적 버그(쿠폰을 한 번 더 쓰게 함)가 함께 있는 앱: 다섯 걸음짜리 반례를 기본 설정으로 찾아낸다",
    changes: SHARE_AND_SIXTH_USE, truth: ["coupon_share_truth.rb", true],
    proofs: ["coupon_share_proof.rb"], exit: 1,
    verdicts: { "쿠폰은 정해진 횟수까지만 쓴다" => "refuted" },
    reenact: "coupon_share_trace.rb", refutes: "쿠폰은 정해진 횟수까지만 쓴다"
  },
  {
    name: "테스트 DB가 db/schema.rb보다 한 버전 뒤처져 있음(동료의 마이그레이션을 받아 온 직후): Rails가 하듯 다시 만들고, 그랬다는 것과 지워진 행을 알린다",
    prepare: [%w[bin/rails db:schema:load], %w[bin/rails db:fixtures:load]],
    seed: [["ruby", "-e", PULL_A_MIGRATION]],
    proofs: ["test/proofs/session_proof.rb"], exit: 0, proved_ok: true, tally: { "proved" => 5 },
    says: ["테스트 DB의 스키마가 db/schema.rb보다 오래되어", "그 DB에 들어 있던 행은 이때 지워졌고"]
  },
  # ---- 일상적인 Rails (검토 5) ------------------------------------------------------------
  {
    # 스코프 안의 Time.current는 증명 파일이 읽힐 때 한 번 정해진다. 예전에는 그 낡은 '지금'으로 고른 값으로 탐색해서,
    # 올바른 앱에 반례를 내거나(있을 수 없는 걸음) 버그가 있는 앱을 증명했다.
    name: "행동의 인자를 시각에 달린 스코프로 적은 증명(Subscription.trial_expired): 탐색하지 않고, 그렇게 쓰면 왜 안 되는지와 고칠 길을 알려 준다",
    add: TRIALS[:add], changes: [TRIALS[:tables], DOWNGRADE_KEEPS_SEATS], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["trial_proof.rb"], exit: 3, proved_ok: true,
    says: ["인자를 적은 곳(", "trial_proof.rb:16)에서 시계를 읽었습니다", "subscription: -> { 지금 적은 식 }"]
  },
  {
    name: "같은 증명을 알려 준 대로 고침(-> { Subscription.trial_expired }), 내려가는 구독이 좌석 수를 그대로 두는 버그: 반례를 찾는다",
    add: TRIALS[:add], changes: [TRIALS[:tables], DOWNGRADE_KEEPS_SEATS], prepare: [%w[bin/rails db:schema:load]],
    truth: ["trial_truth.rb", true],
    proofs: ["trial_lambda_proof.rb"], exit: 1, proved_ok: true,
    verdicts: { "쓰는 좌석은 가진 좌석보다 많지 않다" => "refuted", "체험이 끝난 구독이 무료 요금제로 내려간다" => "proved" },
    reenact: "trial_trace.rb", refutes: "쓰는 좌석은 가진 좌석보다 많지 않다", only_here: true
  },
  {
    name: "같은 증명(람다), 올바른 앱: 증명한다",
    add: TRIALS[:add], changes: [TRIALS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["trial_truth.rb", false],
    proofs: ["trial_lambda_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "쓰는 좌석은 가진 좌석보다 많지 않다" => "proved_within_bounds", "체험이 끝난 구독이 무료 요금제로 내려간다" => "proved" }
  },
  {
    # 예전에는 모델 클래스도 파일을 읽을 때의 default_scope로 굳어서, 기한이 지나 보이지 않는 행사를 쓰는 걸음을 만들어 냈다.
    name: "인자가 모델 클래스이고 그 default_scope가 시각에 달린 앱(Offer): '모든 Offer'를 그 순간의 것으로 고르고, 올바른 앱을 증명한다",
    add: TRIALS[:add], changes: [TRIALS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["offer_truth.rb", false],
    proofs: ["offer_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "행사가 쓰인다" => "proved", "행동 redeem 안의 단언은 언제나 통과한다" => "proved_within_bounds" }
  },
  {
    name: "기본 키가 열 두 개인 모델(Seat)의 레코드를 인자로 준 증명: 무엇을 못 하는지와 돌아가는 길을 알려 준다",
    add: SEATS[:add], changes: [SEATS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["seat_proof.rb"], exit: 2,
    verdicts: { "잡힌 좌석에는 잡은 사람이 있다" => "unknown" },
    says: ["기본 키가 열 하나인 모델의 레코드만 쓸 수 있습니다"]
  },
  {
    name: "같은 앱, 알려 준 대로 레코드 대신 좌석 번호를 인자로 줌: 증명한다",
    add: SEATS[:add], changes: [SEATS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["seat_numbers_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "잡힌 좌석에는 잡은 사람이 있다" => "proved", "두 좌석을 서로 다른 사람이 잡는다" => "proved" }
  },
  {
    name: "insert_all로 행을 넣는 앱(시각은 데이터베이스가 채운다): 판정하지 않고, 무엇 때문이고 어떻게 고치는지 알려 준다",
    add: POSTS[:add], changes: [POSTS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["tag_proof.rb"], exit: 2,
    verdicts: { "같은 이름의 태그는 하나뿐이다" => "unknown" },
    says: ["insert_all·upsert_all은 created_at·updated_at을 데이터베이스의 시계로 채웁니다", "created_at: Time.current, updated_at: Time.current"]
  },
  {
    name: "같은 앱을 알려 준 대로 고침(행마다 시각을 직접 줌): 바꿀 때마다 새 행이 생겨 끝나지 않는 세계라고 알려 주고, 범위를 정한 증명은 증명한다",
    add: POSTS[:add], changes: [POSTS[:tables], INSERT_ALL_WITH_TIMESTAMPS], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["tag_proof.rb", "tag_bounded_proof.rb"], exit: 2, options: ["--max-states", "200"], proved_ok: true,
    verdicts: {
      "같은 이름의 태그는 하나뿐이다" => "unknown",
      "두 번까지 바꾸는 동안, 같은 이름의 태그는 하나뿐이다" => "proved_within_bounds"
    },
    tally: { "unknown" => 2, "proved_within_bounds" => 2 },
    says: ["taggings 표의 다음 id(", "행의 수가 아니라 만든 횟수로 범위를 정하세요", "Tagging.maximum(:id).to_i <= 3"]
  },
  {
    name: "낙관적 잠금(lock_version)이 있는 글을 고치는 증명: 고칠 때마다 올라가는 수 때문에 끝나지 않는다고 알려 주고, 그 수에 범위를 정한 증명은 증명한다",
    add: POSTS[:add], changes: [POSTS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["post_edit_proof.rb", "post_edit_bounded_proof.rb"], exit: 2, options: ["--max-states", "200"], proved_ok: true,
    verdicts: { "글에는 제목이 있다" => "unknown", "두 번까지 고치는 동안, 글에는 제목이 있다" => "proved_within_bounds" },
    says: ["posts 표의 lock_version 열", "고칠 때마다 올라가는 수 - lock_version, 카운터 - 도 상태입니다", "Post.maximum(:lock_version).to_i <= 2"]
  },
  {
    name: "증명 파일이 테스트 파일처럼 require_relative \"../test_helper\"로 시작함: 그대로 읽고 증명한다(앱의 테스트를 실행하지 않는다)",
    add: { "test/proofs/relative_helper_proof.rb" => RELATIVE_HELPER_PROOF },
    proofs: ["test/proofs/relative_helper_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "잔액은 음수가 되지 않는다" => "proved" },
    says: ["테스트 DB가 아직 없어서"], unsaid: ["runs,", "assertions,", "스키마가 바뀌었습니다"]
  },
  # ---- 걸음과 걸음 사이에 흐르는 시간 (검토 6) -----------------------------------------------------
  {
    # 탐색의 시계는 시간을 보내는 걸음이 없는 세계의 걸음들을 모두 같은 1초 안에 둔다. 예전에는 "범위 안에서 증명됨"이라고 했다.
    # 두 번째 증명에는 시간이 흐르는 걸음(문 닫기)이 있지만 아무 때나 밟는 '시간만 보내는 걸음'이 아니다: 그런 세계도 다시 걸어 본다.
    name: "온 시각을 초 단위의 Unix 시각으로 적고 맨 나중에 온 사람을 부르는 대기실: 걸음마다 1초를 둔 실제 실행에서 깨지는 것을 찾아낸다",
    add: BETWEEN_STEPS[:add], changes: [BETWEEN_STEPS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["waiting_room_truth.rb", true],
    proofs: ["waiting_room_proof.rb", "waiting_room_closing_proof.rb"], exit: 1,
    verdicts: {
      "먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다" => "refuted",
      "문을 닫는 세계에서도, 먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다" => "refuted"
    },
    says: [
      "걸음마다 그 앞에 1초를 두고 한 실제 실행에서 찾았습니다", "action(:wait) { travel 1.second }",
      "이 세계에는 시간을 보내는 걸음이 없어서", "이 세계에는 아무 때나 밟을 수 있는 '시간만 보내는 걸음'이 없어서"
    ],
    reenact: "waiting_room_trace.rb", only_here: true,
    refutes: [
      "먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다",
      "문을 닫는 세계에서도, 먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다"
    ]
  },
  {
    name: "같은 대기실, 보고서가 알려 준 대로 기다리는 걸음을 적은 증명(action(:wait) { travel 1.second }): 탐색이 바로 반례를 찾는다",
    add: BETWEEN_STEPS[:add], changes: [BETWEEN_STEPS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["waiting_room_wait_proof.rb"], exit: 1,
    verdicts: { "기다리는 걸음이 있는 세계에서, 먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다" => "refuted" },
    unsaid: ["실제 실행에서 찾았습니다"],
    reenact: "waiting_room_trace.rb", only_here: true,
    refutes: "기다리는 걸음이 있는 세계에서, 먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다"
  },
  {
    name: "먼저 온 사람을 부르는 올바른 대기실: 걸음마다 1초를 두고 다시 걸어 본 뒤에 증명하고, 기다리는 걸음이 있는 증명은 그 걸음이 든 실행으로 봤다고 말한다",
    add: BETWEEN_STEPS[:add], changes: [BETWEEN_STEPS[:tables], CALL_THE_FIRST], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["waiting_room_proof.rb", "waiting_room_wait_proof.rb"], exit: 0, proved_ok: true,
    verdicts: {
      "먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다" => "proved_within_bounds",
      "기다리는 걸음이 있는 세계에서, 먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다" => "proved_within_bounds"
    },
    says: ["걸음마다 그 앞에 1초를 두고도 한 번씩", "아무 때나 밟을 수 있는 '1초만 보내는 걸음'(wait)이 끼어든 실행들로 봤습니다"]
  },
  {
    # 같은 1초 안에서는 고쳐도 updated_at이 created_at과 같거나(초 단위 열) 0.5초 문턱을 넘지 않는다. 예전에는 "증명됨"이라고 했다.
    name: "'고친 적이 있는가'를 초 단위 시각이나 0.5초 문턱으로 아는 앱이 고친 것을 지운다: 걸음마다 1초를 둔 실제 실행에서 깨지는 것을 찾아낸다",
    add: BETWEEN_STEPS[:add], changes: [BETWEEN_STEPS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["kept_truth.rb", true],
    proofs: ["draft_proof.rb", "sketch_proof.rb"], exit: 1,
    verdicts: { "보관해도 초안은 사라지지 않는다" => "refuted", "보관해도 밑그림은 사라지지 않는다" => "refuted" },
    says: ["걸음마다 그 앞에 1초를 두고 한 실제 실행에서 찾았습니다"],
    reenact: "kept_trace.rb", only_here: true,
    refutes: ["보관해도 초안은 사라지지 않는다", "보관해도 밑그림은 사라지지 않는다"]
  },
  {
    # 두 번의 클릭 사이에 구간이 바뀌는 일은 같은 1초 안에서는 없고, 1초 간격이어도 열 번에 한 번이다. 예전에는 "증명됨"이라고 했다.
    name: "중복 결제를 '금액과 10초 구간의 번호'로 막는 앱: 구간이 바뀌는 곳의 양쪽에 떨어진 두 번의 클릭을, 분이 바뀌는 곳에 시계를 맞춘 실제 실행에서 찾아낸다",
    add: BETWEEN_STEPS[:add], changes: [BETWEEN_STEPS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["charge_truth.rb", true],
    proofs: ["charge_proof.rb", "charge_pinned_proof.rb"], exit: 1,
    verdicts: { "연달아 눌러도 한 번만 결제된다" => "refuted", "구간이 바뀌기 직전에 시작해도, 연달아 눌러도 한 번만 결제된다" => "refuted" },
    says: [
      "실행마다 마지막 걸음이 분이 바뀐 직후에 오도록 시계를 맞췄고", "에 맞추고 걸음마다 그 앞에 1초를 두고 다시 실행해 재현했습니다",
      "구간이 바뀌는 때를 보려면 clock으로 시작 시각을 그 직전에 맞춥니다"
    ],
    reenact: "charge_trace.rb", only_here: true,
    refutes: ["연달아 눌러도 한 번만 결제된다", "구간이 바뀌기 직전에 시작해도, 연달아 눌러도 한 번만 결제된다"]
  },
  {
    # 탐색의 시계는 초의 맨 앞에서 시작한다. 예전에는 "범위 안에서 증명됨"이라고 했다.
    name: "표의 시작 시각을 초 단위로 반올림하는 앱(Time.current.round): 초의 뒷부분에서 시작한 실제 실행에서 깨지는 것을 찾아낸다",
    add: BETWEEN_STEPS[:add], changes: [BETWEEN_STEPS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["pass_truth.rb", true],
    proofs: ["pass_proof.rb"], exit: 1,
    verdicts: { "방금 끊은 표는 바로 쓸 수 있다" => "refuted" },
    says: ["시계를 초의 뒷부분(0.6초 지난 때)에서 시작한 실제 실행에서 찾았습니다", "Time.current.round"],
    reenact: "pass_trace.rb", only_here: true, refutes: "방금 끊은 표는 바로 쓸 수 있다"
  },
  {
    # 반례는 진짜이지만, 걸음을 손으로 천천히 따라 하면 나타나지 않는다. 예전 보고서에는 그 말이 없었다.
    # (걸음이 하나뿐인 반례라서 "걸음과 걸음 사이"가 아니라 "setup에 곧바로 이어"라고 말한다.)
    name: "로그아웃한 바로 그 초에 발급된 토큰을 받아 주는 앱: 반례를 내고, setup에 곧바로 이어 실행할 때만 일어나는 일이라고 말한다",
    add: BETWEEN_STEPS[:add], changes: [BETWEEN_STEPS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["sign_out_truth.rb", true],
    proofs: ["sign_out_proof.rb"], exit: 1,
    verdicts: { "모두 로그아웃한 뒤에는 옛 토큰을 쓸 수 없다" => "refuted" },
    says: ["setup에 곧바로 이어 걸음을 실행할 때 일어나는 일입니다", "손으로 천천히 따라 하면 재현되지 않습니다"],
    unsaid: ["걸음과 걸음 사이가 1초가 안 될 때"],
    reenact: "sign_out_trace.rb", only_here: true, refutes: "모두 로그아웃한 뒤에는 옛 토큰을 쓸 수 없다"
  },
  {
    # 걸음 앞에 1밀리초 남짓을 둔 실제 실행에서 찾은 반례. 예전 보고서는 "실제로는 한 걸음이 앞 걸음보다 한참 뒤에 오므로"라고 했는데,
    # 한참 뒤(0.5초 넘어서)에 오면 바로 이 반례가 나타나지 않는다.
    name: "만든 지 1밀리초에서 0.5초 사이에 고친 카드를 알리지 않는 앱: 걸음 앞에 시간을 둔 실제 실행에서 찾아내고, setup에 곧바로 이어 실행할 때만 일어나는 일이라고 말한다",
    add: BETWEEN_STEPS[:add], changes: [BETWEEN_STEPS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["card_truth.rb", true],
    proofs: ["card_proof.rb"], exit: 1,
    verdicts: { "고친 카드는 지켜보는 사람에게 알려져 있다" => "refuted" },
    says: ["걸음마다 그 앞에 시간을 두고 다시 실행해 재현했습니다", "setup에 곧바로 이어 걸음을 실행할 때 일어나는 일입니다"],
    unsaid: ["한참 뒤에 오므로", "걸음과 걸음 사이가 1초가 안 될 때"],
    reenact: "card_trace.rb", only_here: true, refutes: "고친 카드는 지켜보는 사람에게 알려져 있다"
  },
  {
    # 토큰에는 만료 시각이 밀리초까지 들어 있다. 예전에는 링크를 한 번만 만드는 증명도 "모름"이었고, 고칠 길도 없었다(Rails의 토큰이므로).
    name: "Rails의 비밀번호 재설정 토큰(generate_token_for)을 쓰는 올바른 앱: 링크를 한 번 만드는 증명은 증명하고, 걸음마다 새로 만드는 증명은 판정하지 않고 왜인지와 고칠 길을 알려 준다",
    add: BETWEEN_STEPS[:add], changes: [BETWEEN_STEPS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["reset_truth.rb", false],
    proofs: ["reset_once_proof.rb", "reset_twice_proof.rb"], exit: 2, proved_ok: true,
    verdicts: { "한 번 쓴 링크로는 다시 바꿀 수 없다" => "proved", "다시 만든 링크도, 한 번 쓰면 다시 쓸 수 없다" => "unknown" },
    says: ["Rails가 서명한 토큰이 들어 있습니다", "@token ||= ..."]
  },
  # ---- Proven의 시계 밖에서 정해지는 시간 (검토 6) ---------------------------------------------------
  {
    # 예전에는 sleep이 그냥 지나가서(시계가 흐르지 않아서), 맡은 것이 풀리지 않는 세계를 보고 "범위 안에서 증명됨"이라고 했다.
    name: "맡아 둔 좌석이 풀린 뒤에도 확정해 주는 앱, 풀리기를 sleep으로 기다리는 증명: sleep 2는 시계를 2초 보내서 반례를 찾고, sleep 1.1은 판정하지 않는다",
    add: OFF_THE_CLOCK[:add], changes: [OFF_THE_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["hold_truth.rb", true],
    proofs: ["hold_wait_proof.rb", "hold_nap_proof.rb"], exit: 1,
    verdicts: {
      "한 좌석이 두 사람에게 확정되지 않는다" => "refuted",
      "1.1초를 쉬는 세계에서도, 한 좌석이 두 사람에게 확정되지 않는다" => "unknown"
    },
    says: ["걸음 안에서 초 단위로 떨어지지 않는 시간을 쉬었습니다(sleep 1.1", "sleep 2는 travel 2.seconds와 같습니다"],
    reenact: "hold_trace.rb", only_here: true, refutes: "한 좌석이 두 사람에게 확정되지 않는다"
  },
  {
    # 예전에는 앱의 sleep 1이 그냥 지나가서 같은 초의 번호가 한 번 더 나왔고, 올바른 앱에 "반례"를 냈다.
    name: "번호가 겹치면 1초를 쉬고 다음 초의 번호를 쓰는 올바른 앱(앱 안의 sleep 1): 증명하고, 걸음마다 1초를 두고도 다시 걸어 본다",
    add: OFF_THE_CLOCK[:add], changes: [OFF_THE_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["receipt_truth.rb", false],
    proofs: ["receipt_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "영수증 번호는 겹치지 않는다" => "proved_within_bounds" },
    says: ["걸음마다 그 앞에 1초를 두고도 한 번씩"]
  },
  {
    # 예전에는 올바른 앱에 "반례"를 냈다(travel 3.seconds 뒤에 건드린 파일이 Proven의 시계로는 3초 전의 것으로 보여서).
    name: "살아 있다는 신호를 파일의 시각으로 주고받는 올바른 앱(File.mtime): 반례를 내지 않고, 파일의 시각은 Proven의 시계를 따르지 않는다고 알린다",
    add: OFF_THE_CLOCK[:add], changes: [OFF_THE_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["pulse_truth.rb", false],
    proofs: ["pulse_proof.rb"], exit: 2,
    verdicts: { "방금 신호를 보낸 작업자를 다시 띄우지 않는다" => "unknown" },
    says: ["앱이 파일의 시각을 읽었습니다(app/models/worker.rb:7", "touched_at: Time.current"]
  },
  {
    # 다른 프로그램이 읽는 시각도 운영체제의 시계다. 예전에는 올바른 앱에 "반례"를 냈다.
    name: "살아 있다는 신호의 시각을 date 명령으로 얻는 올바른 앱(`date +%s`): 반례를 내지 않고, 다른 프로그램은 Proven의 시계를 보지 못한다고 알린다",
    add: OFF_THE_CLOCK[:add], changes: [OFF_THE_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["beacon_truth.rb", false],
    proofs: ["beacon_proof.rb"], exit: 2,
    verdicts: { "방금 신호를 보낸 것을 다시 띄우지 않는다" => "unknown" },
    says: ["앱이 다른 프로그램을 실행했습니다(date +%s — app/models/beacon.rb:4", "Time.current를 쓰면 확인할 수 있습니다"]
  },
  {
    # 예전에는 앱이 쥔 메서드가 부팅이 끝난 뒤 NoMethodError로 죽었다(Proven이 걸어 둔 듣는 메서드였고, 그것이 부르는 이름을
    # Proven이 지웠다). 예외를 삼키는 이 앱은 "아무도 이용권을 쓰지 못하는 앱"이 되어, 쓸 수 있다는 것이 거짓이 됐다.
    name: "부팅할 때 시계를 쥐어 두는 올바른 앱(config.x.now = Time.method(:now)): 앱이 하던 대로 돌고, 쥔 시계도 Proven의 시계를 따른다",
    add: HELD_CLOCK[:add], changes: [HELD_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", false],
    proofs: ["voucher_proof.rb"], exit: 0,
    verdicts: {
      "한 번만 쓸 수 있다" => "proved_within_bounds", "6초가 지난 이용권은 쓸 수 없다" => "proved_within_bounds",
      "제때 온 이용권은 쓸 수 있다" => "proved"
    },
    proved_ok: true, unsaid: ["문제 "]
  },
  {
    # 예전에는 같은 까닭으로 "한 번만 쓸 수 있다"가 증명됐다: 아무도 쓰지 못하니 두 번 쓸 수도 없었다.
    name: "부팅할 때 시계를 쥐어 두는 앱, 쓴 이용권을 또 쓸 수 있는 버그: 증명됐다고 하지 않고 반례로 잡는다",
    add: HELD_CLOCK[:add], changes: [HELD_CLOCK[:tables], USED_TWICE], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", true],
    proofs: ["voucher_proof.rb"], exit: 1,
    verdicts: { "한 번만 쓸 수 있다" => "refuted" },
    reenact: "voucher_trace.rb", only_here: true, refutes: ["한 번만 쓸 수 있다"]
  },
  {
    # 예전에는 부팅이 끝나면 Timecop이 얹은 메서드를 Proven이 치워 버렸고(앱의 것을 바꾼 것이다), Timecop이 쥔 메서드는 죽어 있었다.
    name: "시계를 감싸는 gem(Timecop)을 부팅할 때 읽고, 그 시계를 쥐어 두는 올바른 앱: 판정이 같고, gem이 얹은 것을 치우지 않는다",
    add: HELD_CLOCK[:add].merge(TIMECOP_AT_BOOT), changes: [HELD_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", false],
    proofs: ["voucher_proof.rb"], exit: 0,
    verdicts: {
      "한 번만 쓸 수 있다" => "proved_within_bounds", "6초가 지난 이용권은 쓸 수 없다" => "proved_within_bounds",
      "제때 온 이용권은 쓸 수 있다" => "proved"
    },
    proved_ok: true, unsaid: ["문제 "]
  },
  {
    # Timecop은 문을 건드리지 않고 제 시계만 움직인다. 앱은 Proven의 시계를 보므로 시간은 흐르지 않았고, 예전 같으면
    # (죽지 않게만 고쳤다면) 올바른 앱에 "반례"가 났다.
    name: "증명이 Timecop.travel로 시간을 보낸다: 증명도 반례도 내지 않고, travel을 쓰라고 알린다",
    add: HELD_CLOCK[:add].merge(TIMECOP_AT_BOOT), changes: [HELD_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", false],
    proofs: ["voucher_timecop_proof.rb"], exit: 2,
    verdicts: { "6초가 지난 이용권은 쓸 수 없다" => "unknown" },
    says: ["시계를 바꾸는 다른 도구(Timecop 같은 것)가 시간을 멈추거나 움직여 놓은 채입니다", "Timecop.travel 대신 travel / travel_to를",
           "블록을 받는 형태"]
  },
  {
    # 예전에는 세계 안에서 Stamp.now가 평범한 Time을 돌려줬고(앱의 메서드가 없는 객체다), 제 initialize를 거친 Stamp.new는
    # 운영체제의 시계로 채워졌다: travel로 보낸 시간이 거기에는 흐르지 않아서, 올바른 앱에 "6초가 지나도 쓸 수 있다"는 반례가 났다.
    name: "Time을 상속한 클래스로 지금을 묻는 올바른 앱(Stamp.now, 제 initialize를 거치는 Stamp.new): 제 클래스의 것을 받고, 그 시각은 Proven의 시계의 것이다",
    add: HEIR_CLOCK[:add], changes: [HEIR_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", false],
    proofs: ["voucher_proof.rb"], exit: 0,
    verdicts: {
      "한 번만 쓸 수 있다" => "proved_within_bounds", "6초가 지난 이용권은 쓸 수 없다" => "proved_within_bounds",
      "제때 온 이용권은 쓸 수 있다" => "proved"
    },
    proved_ok: true, unsaid: ["문제 "]
  },
  {
    name: "Time을 상속한 클래스로 지금을 묻는 앱, 쓴 이용권을 또 쓸 수 있는 버그: 반례로 잡는다",
    add: HEIR_CLOCK[:add], changes: [HEIR_CLOCK[:tables], USED_TWICE], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", true],
    proofs: ["voucher_proof.rb"], exit: 1,
    verdicts: { "한 번만 쓸 수 있다" => "refuted" },
    reenact: "voucher_trace.rb", only_here: true, refutes: ["한 번만 쓸 수 있다"]
  },
  {
    # 예전에는 알림의 시각이 실제 시계의 것이어서, 올바른 앱에 "반례"를 내거나 세계가 닫히지 않았다.
    name: "Active Support 알림이 준 시각(started)을 색인에 적는 올바른 앱: 알림의 시각도 Proven의 시계에서 나오고, 증명한다",
    add: OFF_THE_CLOCK[:add], changes: [OFF_THE_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["article_truth.rb", false],
    proofs: ["article_proof.rb", "reindex_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "낸 글은 검색에 반영되어 있다" => "proved_within_bounds", "글은 하나다" => "proved" }
  },
  {
    # 예전에는 실제 시계의 '올해'를 간직한 클래스로 탐색해서, 2030년에 시작한 앱에서는 거짓인 성질을 "증명됨"이라고 했다.
    name: "'올해'를 클래스 본문에서 읽는 앱(1900..Date.current.year), 2030년에 시작하는 증명: 증명 파일이 클래스를 먼저 부르면 판정하지 않고, 세계 안에서 처음 부르면 2030년에 시작한 앱 그대로 반례를 찾는다",
    add: OFF_THE_CLOCK[:add], changes: [OFF_THE_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["book_truth.rb", true],
    proofs: ["book_named_proof.rb", "book_unnamed_proof.rb"], exit: 1,
    verdicts: {
      "(이름을 부른 증명) 2030년 책은 아직 없다" => "unknown",
      "(이름을 부른 증명) 올해(2030년) 나온 책을 등록할 수 있다" => "unknown",
      "2030년 책은 아직 없다" => "refuted",
      "올해(2030년) 나온 책을 등록할 수 있다" => "proved"
    },
    says: ["로드되면서 시계를 읽었습니다(app/models/book.rb:2)", "->(record) { 1900..Date.current.year }"],
    reenact: "book_trace.rb", only_here: true, refutes: "2030년 책은 아직 없다"
  },
  # ---- 값이 블록에서 블록으로 넘어갈 때 (검토 6) ---------------------------------------------------
  {
    # 예전에는 변수에 담긴 시각이 다음 블록으로 넘어가면서 고정된 차이(-05:00)만 아는 시각이 됐다:
    # 올바른 앱에 "반례"를 내고, UTC에서 셈하는 버그는 "증명됨"이라고 했다.
    name: "서머타임이 있는 시간대(TZ=America/New_York)의 Time.now를 변수에 담아 쓰는 증명: 시각은 자기 시간대를 안 채로 넘어가고, 올바른 발급은 증명하고 UTC에서 여섯 달을 더하는 발급은 반례를 찾는다",
    add: PROMOTION, env: { "TZ" => "America/New_York" },
    truth: ["issued_truth.rb", true],
    proofs: ["issued_proof.rb", "issued_utc_proof.rb"], exit: 1, proved_ok: true,
    verdicts: {
      "쿠폰은 발급 여섯 달 뒤 같은 시각에 끝난다" => "proved",
      "UTC에서 셈하는 앱에서도, 쿠폰은 발급 여섯 달 뒤 같은 시각에 끝난다" => "refuted"
    },
    reenact: "issued_trace.rb", only_here: true, refutes: "UTC에서 셈하는 앱에서도, 쿠폰은 발급 여섯 달 뒤 같은 시각에 끝난다"
  },
  # ---- 프로세스에 무엇이 로드되어 있는가 (검토 6) --------------------------------------------------
  {
    # 예전에는 증명 파일을 읽으면서 로드된 BulkRule을 모든 프로세스가 물려받아 "범위 안에서 증명됨"이라고 했다.
    name: "배송 규칙을 ShippingRule.subclasses로 찾는 앱, 인자의 범위를 앱의 상수로 적은 증명(1..(BulkRule::LIMIT + 1)): 탐색하지 않고, 왜 안 되는지와 고칠 길을 알려 준다",
    add: SHIPPING_RULES, changes: SHIPPING_RULES_CHECK,
    proofs: ["limit_constant_proof.rb"], exit: 3, proved_ok: true,
    says: ["limit_constant_proof.rb:10: 증명 파일을 읽는 동안 앱의 클래스 BulkRule이(가) 로드됐습니다", "지금 적은 식을 그대로 -> { } 안에 넣어"]
  },
  {
    name: "같은 앱, 알려 준 대로 고친 증명(-> { 1..(BulkRule::LIMIT + 1) })과, 걸음 성질의 블록이 그 상수를 부르는 증명: 새 프로세스의 첫 걸음에서 깨지는 실행을 찾아낸다",
    add: SHIPPING_RULES, changes: SHIPPING_RULES_CHECK, truth: ["limit_truth.rb", true],
    proofs: ["limit_lambda_proof.rb", "limit_step_proof.rb"], exit: 1,
    verdicts: {
      "범위를 람다로 적어도, 한도를 넘는 주문은 배송되지 않는다" => "refuted",
      "걸음 성질이 규칙을 불러도, 한도를 넘는 주문은 배송되지 않는다" => "refuted"
    },
    says: ["이 프로세스는 이 길에 쓰이는 것만 로드했습니다"],
    reenact: "limit_trace.rb", only_here: true,
    refutes: ["범위를 람다로 적어도, 한도를 넘는 주문은 배송되지 않는다", "걸음 성질이 규칙을 불러도, 한도를 넘는 주문은 배송되지 않는다"]
  },
  {
    # 예전에는 '덜 로드된 프로세스'가 상태에 이름이 적힌 클래스("BulkRule")를 먼저 로드하고 걸음을 실행해서 "증명됨"이라고 했다.
    name: "같은 앱에 규칙을 켜고 끄는 표가 있고, setup이 규칙의 이름이 적힌 행을 만드는 증명: 이름이 적혀 있다고 클래스를 먼저 로드하지 않고, 새 프로세스의 첫 걸음에서 깨지는 실행을 찾아낸다",
    add: RULE_SETTINGS[:add], changes: SHIPPING_RULES_CHECK + [RULE_SETTINGS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["rule_setting_truth.rb", true],
    proofs: ["rule_setting_proof.rb"], exit: 1,
    verdicts: { "규칙을 켜는 행이 있어도, 큰 주문은 배송되지 않는다" => "refuted" },
    reenact: "rule_setting_trace.rb", only_here: true, refutes: "규칙을 켜는 행이 있어도, 큰 주문은 배송되지 않는다"
  },
  {
    # 예전에는 이 두 문으로 뽑는 것을 듣지 못해서, 백 번에 한 번 타는 코드를 한 번도 못 본 채 "증명됨"이라고 했다.
    name: "백 번에 한 번 잔액 검사를 빼먹는 앱, 뽑는 문이 sample(random: SecureRandom): 무작위로 뽑았다고 알리고 판정하지 않는다",
    changes: CANARY_BY_SECURE_SAMPLE, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(sample — app/services/withdraw.rb"]
  },
  {
    name: "서버 300대 가운데 한 대가 잔액 검사를 빼먹는 앱, 뽑는 문이 Active Record 관계의 sample(Server.all.sample): 무작위로 뽑았다고 알리고 판정하지 않는다",
    add: SERVERS[:add], changes: CANARY_BY_RELATION_SAMPLE + [SERVERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["canary_servers_truth.rb", true],
    proofs: ["canary_servers_proof.rb"], exit: 2,
    verdicts: { "서버를 무작위로 골라도, 잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(sample — app/services/withdraw.rb"]
  },
  {
    # 예전에는 생성기가 만들어지는 것만 들었고(Random.new), 그것도 세계 안에서만 들었다. 부팅할 때 만들어 둔 생성기가 내는 수는
    # 듣지 못해서, 백 번에 한 번 타는 코드를 한 번도 못 본 채 "증명됨"이라고 했다.
    name: "백 번에 한 번 잔액 검사를 빼먹는 앱, 뽑는 문이 부팅할 때 만들어 둔 생성기(config.x.dice = Random.new)의 rand: 무작위로 뽑았다고 알리고 판정하지 않는다",
    add: BOOT_GENERATOR, changes: CANARY_BY_BOOT_GENERATOR, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(Random#rand — app/services/withdraw.rb", "이 블록 안에서 씨앗을 주어 만든 것이 아닙니다"]
  },
  {
    # Proven이 띄우는 프로세스는 모두 한 번의 부팅에서 갈라져 나온다: 부팅할 때 만든 생성기를 같은 자리에서 물려받고, 같은 수를 뽑는다.
    # 한 프로세스가 드문 수를 만나 깨졌으면 "새 프로세스에서 다시 실행"해도 똑같이 깨진다. 그것을 재현이라고 하면, 실제 앱에서는 백 번에 한 번만
    # 일어나는 일을 "이 걸음으로 재현된다"고 말하게 된다. (고치기 전에는 그랬다: 같은 함정이 돌릴 때마다 모름이기도 반례이기도 했다.)
    name: "같은 앱, 그 생성기의 첫 수가 마침 드문 수일 때(DICE_SEED=48): 다시 실행해 같게 나와도 물려받은 수 덕분일 수 있으므로 반례라고 하지 않고, 본 것과 까닭을 말한다",
    add: LOADED_GENERATOR, changes: CANARY_BY_BOOT_GENERATOR, truth: ["canary_truth.rb", true], env: { "DICE_SEED" => "48" },
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["처음부터 다시 실행해도 같았습니다. 하지만 그 실행은 앱이 미리 만들어 둔 생성기", "(Random#rand — app/services/withdraw.rb",
      "반례로 삼지 않습니다", "다시 실행한 과정(같은 일이 일어났지만, 위에 적은 이유로 재현으로 치지 않음)", "1. withdraw(account: Account#1)"],
    unsaid: ["다시 실행해 재현했습니다"]
  },
  {
    # 알려진 한계를 적어 둔 것이다. 뽑힌 수와 상관없이 깨지는 버그도, 가는 길에 물려받은 생성기에서 수를 뽑으면 Proven은 "그 수 덕분"인지
    # 가르지 못한다. 틀린 말을 하지 않는 쪽을 고른다: 반례라고 하지 않고, 깨지는 실행을 보았다는 것과 까닭을 말한다.
    name: "잔액 검사가 없는 출금, 가는 길에 부팅할 때 만들어 둔 생성기에서 수를 뽑는다: 깨지는 실행을 보았다고 말하되 반례라고는 하지 않는다(알려진 한계)",
    add: BOOT_GENERATOR, changes: UNCHECKED_WITH_A_DRAW, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["처음부터 다시 실행해도 같았습니다. 하지만 그 실행은 앱이 미리 만들어 둔 생성기", "(Random#rand — app/services/withdraw.rb",
      "어떤 수가 뽑혀도 일어나는 일인지 Proven은 가를 수 없습니다", "1. withdraw(account: Account#1)"],
    unsaid: ["다시 실행해 재현했습니다"]
  },
  {
    # 뽑힌 수와 상관없이 깨지는 버그는, 가는 길에 앱이 수를 뽑더라도(프로세스마다 다른 수가 뽑히는 문으로) 반례로 낸다.
    # 한 번 다시 실행해 같았다고 믿지 않는다: 스무 번 실행해 스무 번 모두 같았다는 것과, 그 길에서 앱이 수를 뽑는다는 것을 반례에 적는다.
    name: "잔액 검사가 없는 출금, 가는 길에 rand로 수를 뽑는다(쓰지는 않는다): 스무 번 다시 실행해 모두 같았던 것을 반례로 내고, 그렇게 확인했다고 적는다",
    changes: UNCHECKED_WITH_A_RAND, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 1,
    verdicts: { "잔액은 음수가 되지 않는다" => "refuted" },
    says: ["무작위로 수를 뽑았습니다(rand — app/services/withdraw.rb", "빈 데이터베이스에서 처음부터 다시 실행해 재현했습니다",
      "(새 프로세스에서 처음부터 20번 실행했고, 20번 모두 같았습니다. 이 실행에서 앱은 무작위로 수를 뽑습니다: rand — app/services/withdraw.rb"],
    reenact: "canary_trace.rb", refutes: "잔액은 음수가 되지 않는다"
  },
  {
    # 뽑힌 수에 달린 버그는 다시 실행하면 그 몫만큼만 다시 나타난다. 한 번 다시 실행해 같았다고 반례로 내면, 적힌 걸음을 따라 한 사람은
    # 네 번에 세 번은 아무 일도 보지 못한다. (예전에는 실행할 때마다 "모름"과 "✘ 반례 … 재현했습니다"가 갈렸다.)
    name: "네 번에 한 번 잔액 검사를 빼먹는 앱(rand(4) == 0): 깨지는 실행을 보았다고 말하되, 다시 실행하면 매번 같지는 않으므로 반례라고 하지 않는다",
    changes: canary.("rand(4) == 0"), truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(rand — app/services/withdraw.rb", "그 수 때문일 수도 있고", "일어나기도 하고 안 일어나기도 하는 일", "반례로 삼지 않습니다"],
    unsaid: ["다시 실행해 재현했습니다"]
  },
  {
    # Ruby의 문에서 들리지 않는 무작위(SQL의 random())에서도 같아야 한다. 스무 번 확인은 무엇을 들었는지와 상관없이 한다.
    name: "잔액 검사가 없는 출금, 가는 길에 데이터베이스에게 무작위 값을 요청한다(쓰지는 않는다): 스무 번 다시 실행해 모두 같았던 것을 반례로 낸다",
    changes: UNCHECKED_WITH_A_DATABASE_DRAW, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 1,
    verdicts: { "잔액은 음수가 되지 않는다" => "refuted" },
    says: ["앱이 데이터베이스에게 무작위 값을 요청했습니다", "빈 데이터베이스에서 처음부터 다시 실행해 재현했습니다",
      "(새 프로세스에서 처음부터 20번 실행했고, 20번 모두 같았습니다.)"],
    reenact: "canary_trace.rb", refutes: "잔액은 음수가 되지 않는다"
  },
  {
    # 예전에는 탐색이 그 한 번을 만나고 한 번 다시 실행해 또 만나면 "✘ 반례"였다. 재현에 실패하면 실제 실행 찾기가 깨지는 실행마다 다시 시도했다.
    name: "네 번에 한 번 잔액 검사를 빼먹는 앱, 수를 데이터베이스가 뽑는다(SELECT abs(random()) % 4): 깨지는 실행을 보았다고 말하되 반례라고 하지 않는다",
    changes: CANARY_BY_DATABASE_DRAW, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["앱이 데이터베이스에게 무작위 값을 요청했습니다", "일어나기도 하고 안 일어나기도 하는 일", "반례로 삼지 않습니다"],
    unsaid: ["다시 실행해 재현했습니다"]
  },
  {
    name: "백 번에 한 번 잔액 검사를 빼먹는 앱, 뽑는 문이 sample(random: 부팅할 때 만들어 둔 생성기): 무작위로 뽑았다고 알리고 판정하지 않는다",
    add: BOOT_GENERATOR, changes: CANARY_BY_GENERATOR_SAMPLE, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(sample — app/services/withdraw.rb"]
  },
  {
    name: "백 번에 한 번 잔액 검사를 빼먹는 앱, 뽑는 문이 클래스의 상수에 둔 생성기(DICE = Random.new), 모든 코드를 미리 읽는 앱(CI=1): 무작위로 뽑았다고 알리고 판정하지 않는다",
    changes: CANARY_BY_CONSTANT_GENERATOR, env: { "CI" => "1" }, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(Random#rand — app/services/withdraw.rb"]
  },
  {
    name: "백 번에 한 번 잔액 검사를 빼먹는 앱, 뽑는 문이 부팅할 때 쥐어 둔 메서드(config.x.roll = Kernel.method(:rand)): 무작위로 뽑았다고 알리고 판정하지 않는다",
    add: HELD_DRAW, changes: CANARY_BY_HELD_DRAW, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(rand — app/services/withdraw.rb"]
  },
  {
    # 뽑는 문을 앞에 얹어(prepend) 부팅 전에 걸면 이런 앱은 rand를 부르는 순간 제자리를 돈다. 문은 메서드가 있던 자리에 선다.
    name: "뽑는 메서드에 별칭을 걸어 제 것을 이어 붙이는 앱(alias_method :rand_without_log, :rand), rand를 쓰는 올바른 출금: 앱은 그대로 돌고, 무작위로 뽑았다고 알린다",
    add: CHAINED_DRAW, changes: [{ file: "app/services/withdraw.rb", change: ["    account.with_lock do\n", "    rand(100) # a number for the metrics\n    account.with_lock do\n"] }],
    truth: ["canary_truth.rb", false], proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(rand — config/initializers/luck.rb:5"]
  },
  {
    name: "뽑는 메서드에 별칭을 걸어 제 것을 이어 붙이는 앱, 백 번에 한 번 잔액 검사를 빼먹는다: 무작위로 뽑았다고 알리고 판정하지 않는다",
    add: CHAINED_DRAW, changes: canary.("rand(100) < 1"), truth: ["canary_truth.rb", true], proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(rand — config/initializers/luck.rb:5"]
  },
  {
    # Proven은 앱을 한 번 부팅한다. 증명을 실행하는 프로세스는 모두 그때 뽑힌 수를 물려받는다. 예전에는 부팅하는 동안 뽑는 것을
    # 듣지 않아서, 백 번에 아흔아홉 번 "증명됨"이라고 했다.
    name: "백 개의 프로세스 가운데 하나가 잔액 검사를 빼먹는 앱(초기화 코드가 config.x.canary = rand(100) < 1): 부팅할 때 뽑았다고 알리고 판정하지 않는다",
    add: BOOT_DRAW, changes: CANARY_BY_BOOT_DRAW, truth: ["canary_boot_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["앱이 부팅하는 동안", "무작위로 수를 뽑았습니다(rand — config/initializers/canary.rb:2)", "값마다 증명을 실행하면"]
  },
  {
    # 일곱 번째 검토(무작위). 예전에는 아래 네 길로 뽑는 것을 듣지 못해서, 백 번에 한 번 타는 코드를 한 번도 못 본 채 "증명됨"이라고 했다:
    # 뽑는 문 바로 위의 프레임이 앱의 코드가 아니면(try는 Active Support의 것, then은 Ruby의 것) 앱이 뽑은 것이 아니라고 보았다.
    name: "백 번에 한 번 잔액 검사를 빼먹는 앱, 뽑는 문이 try(:sample): 무작위로 뽑았다고 알리고 판정하지 않는다",
    changes: CANARY_BY_TRY, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(sample — app/services/withdraw.rb"]
  },
  {
    name: "백 번에 한 번 잔액 검사를 빼먹는 앱, 뽑는 문이 then(&:sample): 무작위로 뽑았다고 알리고 판정하지 않는다",
    changes: CANARY_BY_THEN, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(sample — app/services/withdraw.rb"]
  },
  {
    name: "백 번에 한 번 잔액 검사를 빼먹는 앱, 뽑는 문이 delegate_missing_to로 넘겨받은 sample: 무작위로 뽑았다고 알리고 판정하지 않는다",
    changes: CANARY_BY_DELEGATE_MISSING, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(sample — app/services/withdraw.rb"]
  },
  {
    name: "백 번에 한 번 잔액 검사를 빼먹는 앱, 뽑는 문이 Forwardable로 이름을 바꿔 넘긴 sample(def_delegator :slots, :sample, :pick): 무작위로 뽑았다고 알리고 판정하지 않는다",
    changes: CANARY_BY_FORWARDABLE, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(sample — app/services/withdraw.rb"]
  },
  {
    # 예전에는 생성기의 rand·random_number만 들었다. 부팅할 때 만든 생성기에서 바이트를 받는 것은 듣지 못해서 "증명됨"이었다.
    name: "백 번에 한 번쯤 잔액 검사를 빼먹는 앱, 뽑는 문이 부팅할 때 만들어 둔 생성기의 bytes: 무작위로 뽑았다고 알리고 판정하지 않는다",
    add: BOOT_GENERATOR, changes: CANARY_BY_GENERATOR_BYTES, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(Random#bytes — app/services/withdraw.rb"]
  },
  {
    name: "백 번에 한 번쯤 잔액 검사를 빼먹는 앱, 뽑는 문이 부팅할 때 만들어 둔 생성기의 hex: 무작위로 뽑았다고 알리고 판정하지 않는다",
    add: BOOT_GENERATOR, changes: CANARY_BY_GENERATOR_HEX, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(Random#bytes — app/services/withdraw.rb"]
  },
  {
    name: "백 번에 한 번 잔액 검사를 빼먹는 앱, 뽑는 문이 Random.bytes: 무작위로 뽑았다고 알리고 판정하지 않는다",
    changes: CANARY_BY_RANDOM_BYTES, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(Random.bytes — app/services/withdraw.rb"]
  },
  {
    # 예전에는 씨앗을 준 생성기는 '정해진 수열'로 보았다. 씨앗이 지금 시각이면 그렇지 않다: Proven의 시계는 탐색 내내 같은 초에 머무니
    # 생성기가 늘 같은 수를 냈고, 네 번에 세 번은 "증명됨", 한 번은 운 좋게 걸린 실행을 "반례 … 재현했습니다"라고 했다.
    name: "네 번에 한 번 잔액 검사를 빼먹는 앱, 수를 '지금 시각이 씨앗인 생성기'에서 뽑는다(Random.new(Time.now.to_i).rand(4)): 무작위로 뽑았다고 알리고 판정하지 않는다",
    changes: CANARY_BY_CLOCK_SEED, truth: ["canary_clock_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(Random.new(시각) — app/services/withdraw.rb", "생성기에 씨앗으로 준 값이 지금 시각입니다"],
    unsaid: ["다시 실행해 재현했습니다"]
  },
  {
    # 초 아래 자리만 씨앗으로 쓰면 값만 봐서는 시각인 줄 알 수 없다. 앱이 준 씨앗은 걸음의 결과에 넣어 견준다: 다른 박자로 다시 실행하면 씨앗이 다르다.
    name: "백 번에 한 번 잔액 검사를 빼먹는 앱, 생성기의 씨앗이 시계의 초 아래 자리(Random.new(Time.now.usec)): 다시 실행하니 씨앗이 달랐다고 알리고 판정하지 않는다",
    changes: CANARY_BY_USEC_SEED, truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["앱이 생성기를 만들면서 준 씨앗이 달랐습니다"]
  },
  {
    # 앱이 보내는 SQL에 random()이 없어도, 데이터베이스가 열의 기본값으로 뽑는다. 예전에는 천 번에 구백구십구 번 "증명됨"이었다.
    name: "천 건에 한 건을 데이터베이스가 표본으로 뽑는 앱(열의 기본값이 random()), 뽑힌 방문은 없다는 성질: 데이터베이스가 뽑는다고 알리고 판정하지 않는다",
    add: VISITS[:add], changes: [VISITS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["visit_truth.rb", true],
    proofs: ["visit_proof.rb"], exit: 2,
    verdicts: { "표본으로 뽑힌 방문은 없다" => "unknown" },
    says: ["앱이 데이터베이스에게 무작위 값을 요청했습니다", "기본값 random()으로 채웁니다"]
  },
  {
    # 실제 앱의 프로세스는 모두 srand(42)에서 시작하는 같은 수열을 뽑는다(첫 rand(2)는 0: 첫 출금이 검사를 건너뛴다). Proven이 띄우는
    # 프로세스는 갈라져 나온 것이라 Ruby가 새 씨앗을 준다. 예전에는 그것을 모른 채 "매번 재현되지는 않으므로"라고 했다 - 실제 앱에서는 매번 재현된다.
    name: "부팅할 때 srand(42)로 씨앗을 주는 앱, 두 번에 한 번 잔액 검사를 빼먹는다(rand(2).zero?): 그 씨앗이 여기서는 남아 있지 않다고 알리고 판정하지 않는다",
    add: BOOT_SRAND, changes: canary.("rand(2).zero?"), truth: ["canary_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["앱이 부팅하는 동안 srand로 Ruby의 무작위 생성기에 씨앗을 주었습니다(srand — config/initializers/seed.rb:1)", "갈라져 나온 프로세스의 생성기에 새 씨앗을"],
    unsaid: ["매번 재현되지는 않으므로"]
  },
  {
    # 예전에는 실제 실행이 앞선 걸음에서 거절당해 끝까지 가지 못했는데도 그 실행을 세었고, 거기서 실패한 단언도 적지 않았다:
    # "실제 실행 N개(순서 전부를 한 번씩)를 해 봤고, 거기서도 깨지지 않았습니다" - 거절당한 실행이 그 안에 있는데도.
    name: "세 번에 두 번 거절하는 결제 대행사(rand(3)), 결제는 언제나 성공한다는 단언: 깨지는 실행을 보았다고 말하고, 실제 실행에서 깨지지 않았다고는 하지 않는다",
    add: GATEWAY, proofs: ["pay_proof.rb"], exit: 2,
    verdicts: { "행동 pay 안의 단언은 언제나 통과한다" => "unknown" },
    says: ["무작위로 수를 뽑았습니다(rand — app/services/gateway.rb", "일어나기도 하고 안 일어나기도 하는 일"],
    unsaid: ["거기서도 깨지지 않았습니다", "실제 실행 0개"]
  },
  {
    # 예전에는 무작위로 뽑는 소리가 들리면 탐색을 그 자리에서 멈췄다. 뽑은 수를 쓰지도 않는 한 줄이, 뽑힌 수와 상관없이 깨지는 버그를 가렸다(모름).
    name: "취소해도 포인트를 회수하지 않는 버그, 주문할 때마다 통계용으로 rand(100)을 뽑는다(쓰지는 않는다): 탐색을 멈추지 않고 반례로 잡는다",
    changes: [
      { file: "app/models/order.rb", change: [%(      user.decrement!(:points, quantity) if points_awarded_at\n), ""] },
      {
        file: "app/models/order.rb",
        change: ["      order = new(user: user, product: product, quantity: quantity)\n",
          "      rand(100) # sampled for the metrics\n      order = new(user: user, product: product, quantity: quantity)\n"]
      }
    ],
    proofs: ["test/proofs/order_proof.rb"], exit: 1,
    verdicts: { "포인트는 적립이 기록된 주문의 수량을 합친 것과 같다" => "refuted" },
    says: ["무작위로 수를 뽑았습니다(rand — app/models/order.rb", "20번 모두 같았습니다"],
    reenact: "order.rb", refutes: "포인트는 적립이 기록된 주문의 수량을 합친 것과 같다"
  },
  {
    # 실행할 때마다 새로 뽑는 값(uuid인 id, has_secure_token의 토큰)이 DB에 들어가는 세계. 탐색이 본 것은 믿을 수 없다(같은 걸음이
    # 매번 다른 값을 만든다). 예전에는 실제 실행도 그 값을 인자로 받는 걸음을 따라가지 못했다: 한 실행이 뽑은 값은 다음 실행에 없다
    # (그때는 "적힌 순서대로 가지 못함"이라고 알리고 모름으로 끝났다 - 두 버그를 잡지 못했다). 이제는 그 값이 있던 자리(같은 행의 같은
    # 열)에 이 실행에서 생긴 값을 넣고, 이 실행의 세계가 그 걸음을 내놓는지 확인한 뒤에 밟는다.
    name: "id가 uuid인 청구서, 토큰이 있는 공유 링크(둘 다 버그가 있다): 뽑힌 값을 인자로 받는 걸음을 그 실행에서 뽑힌 값으로 밟아, 두 버그를 반례로 잡는다",
    add: DRAWN_IDS[:add], changes: [DRAWN_IDS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["drawn_ids_truth.rb", true],
    proofs: ["uuid_proof.rb", "token_proof.rb"], exit: 1,
    verdicts: { "금액은 음수가 되지 않는다" => "refuted", "링크는 한 번만 열린다" => "refuted" },
    reenact: "drawn_ids_trace.rb", refutes: ["금액은 음수가 되지 않는다", "링크는 한 번만 열린다"], only_here: true,
    says: ["실행할 때마다 새로 뽑히는 값입니다. 따라 할 때는 그 실행에서 invoices#1의 id에 있는 값을 넣습니다",
           "따라 할 때는 그 실행에서 share_links#1의 token에 있는 값을 넣습니다"],
    unsaid: ["적힌 순서대로 가지 못함"]
  },
  {
    # 같은 두 앱을, 뽑힌 값은 '매번 새롭고 서로 다른 값'일 뿐이라고 적은 증명(opaque_tokens)으로. 탐색이 걸음마다 받은 무작위 바이트를
    # 기억해 두고 같은 걸음에는 같은 바이트를 주므로 세계가 닫히고, 탐색이 찾은 반례를 새로 뽑은 값으로 처음부터 다시 실행해 확인한다.
    name: "같은 두 앱, opaque_tokens를 적은 증명: 탐색이 버그를 찾고, 새로 뽑은 값으로 처음부터 다시 실행해 반례로 확인한다",
    add: DRAWN_IDS[:add], changes: [DRAWN_IDS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["drawn_ids_truth.rb", true],
    proofs: ["uuid_opaque_proof.rb", "token_opaque_proof.rb"], exit: 1,
    verdicts: { "금액은 음수가 되지 않는다" => "refuted", "링크는 한 번만 열린다" => "refuted" },
    reenact: "drawn_ids_trace.rb", refutes: ["금액은 음수가 되지 않는다", "링크는 한 번만 열린다"], only_here: true
  },
  {
    name: "두 버그를 고친 앱, opaque_tokens를 적은 증명: 가정을 보고서에 적고, 무작위 바이트를 새로 뽑아 온 세계를 여러 번 더 실행해 본 뒤 그 가정 아래에서 증명한다",
    add: DRAWN_IDS[:add], changes: [DRAWN_IDS[:tables], *DRAWN_IDS_SOUND], prepare: [%w[bin/rails db:schema:load]],
    truth: ["drawn_ids_truth.rb", false],
    proofs: ["uuid_opaque_proof.rb", "token_opaque_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "금액은 음수가 되지 않는다" => "proved_within_bounds", "링크는 한 번만 열린다" => "proved_within_bounds",
                "열린 링크가 있다" => "proved" },
    says: ["가정 아래 범위 안에서 증명됨", "가정: 무작위로 만든 값", "무작위 바이트를 새로 뽑아서 온 세계를 7번 더"]
  },
  {
    # 남의 앱(fizzy)에서 나온 것: 키가 UUID인 표의 세계가 한도에 닿자 보고서가 "Column.maximum(:id).to_i <= 3"을 권했다. 글자로 된 id의
    # to_i는 언제나 같은 수라서 아무것도 묶지 않는 범위다.
    name: "id가 uuid인 청구서를 내고 거두기를 되풀이하는 증명(건수는 묶었다), opaque_tokens: 닫히지 않는 까닭이 수가 아닌 id라고 알리고, id의 최댓값으로 묶으라고 하지 않는다",
    add: DRAWN_IDS[:add], changes: [DRAWN_IDS[:tables], *DRAWN_IDS_SOUND], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["uuid_churn_proof.rb"], options: ["--max-states", "60"], exit: 2,
    verdicts: { "금액은 음수가 되지 않는다" => "unknown" },
    says: ["invoices 표의 id 열", "invoices 표의 id는 수가 아니라 행마다 새로 정해지는 값입니다", "@made = @made.to_i + 1", "do @made.to_i <= 3 end"],
    unsaid: ["maximum(:id)"]
  },
  {
    name: "같은 세계, 보고서가 알려 준 대로 낸 횟수를 증명의 변수로 세어 묶은 증명: 닫히고, 가정 아래 범위 안에서 증명한다",
    add: DRAWN_IDS[:add], changes: [DRAWN_IDS[:tables], *DRAWN_IDS_SOUND], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["uuid_churn_counted_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "금액은 음수가 되지 않는다" => "proved_within_bounds", "낸 청구서를 모두 거둔다" => "proved" },
    says: ["가정 아래 범위 안에서 증명됨"]
  },
  {
    name: "두 버그를 고친 앱, 가정을 적지 않은 증명: 증명됐다고 하지 않고, 달라진 것이 무작위로 만든 값뿐이라고 알리며 opaque_tokens를 안내한다",
    add: DRAWN_IDS[:add], changes: [DRAWN_IDS[:tables], *DRAWN_IDS_SOUND], prepare: [%w[bin/rails db:schema:load]],
    truth: ["drawn_ids_truth.rb", false],
    proofs: ["uuid_proof.rb", "token_proof.rb"], exit: 2,
    verdicts: { "금액은 음수가 되지 않는다" => "unknown", "링크는 한 번만 열린다" => "unknown" },
    says: ["달라진 것은 무작위로 만든 긴 값", "opaque_tokens 한 줄"]
  },
  {
    # 값의 내용 가운데 가장 흔히 기대게 되는 것은 크기 순서다: id가 uuid인 모델의 first는 '뽑힌 값이 가장 작은' 레코드다. 값을 그냥 새로
    # 뽑으면 두 값의 순서가 탐색 때와 같을 때가 절반이라, 그런 코드는 두 번에 한 번 그냥 지나간다. 그래서 순서가 반대가 되게 뽑는다.
    name: "두 버그를 고친 앱, 깎을 청구서를 Invoice.first(id 순서)로 고르는 증명, opaque_tokens: 값의 크기 순서를 뒤집어 뽑아 고르는 청구서가 달라지는 것을 알리고 증명됐다고 하지 않는다",
    add: DRAWN_IDS[:add], changes: [DRAWN_IDS[:tables], *DRAWN_IDS_SOUND], prepare: [%w[bin/rails db:schema:load]],
    truth: ["drawn_ids_truth.rb", false],
    proofs: ["uuid_first_proof.rb"], exit: 2,
    verdicts: { "금액은 음수가 되지 않는다" => "unknown" },
    says: ["거기서 할 수 있는 걸음의 목록이 탐색 때와 달랐습니다", "에 해당하는 걸음이 이번에는 없습니다", "내용에 기대지 않는 것으로 고르면 됩니다"],
    unsaid: ["가정 아래 범위 안에서 증명됨"]
  },
  {
    # opaque_tokens는 가정이다: 앱이 뽑힌 값의 내용에 따라 다르게 동작하지 않는다는. 이 앱은 토큰의 글자들로 샤드 번호를 정한다 - 값의
    # 내용에 기댄다. 탐색은 걸음마다 뽑힌 값 하나씩만 봤으므로, 무작위 바이트를 새로 뽑아 온 세계를 다시 실행해 보고 달라진 것을 알린다.
    name: "토큰의 내용으로 샤드 번호를 정하는 앱, opaque_tokens를 적은 증명: 값을 새로 뽑으면 토큰 말고 다른 것이 달라진다고 알리고 증명됐다고 하지 않는다",
    add: SHARDED_LINKS[:add], changes: [SHARDED_LINKS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["link_truth.rb", false],
    proofs: ["token_opaque_proof.rb"], exit: 2,
    verdicts: { "링크는 한 번만 열린다" => "unknown", "열린 링크가 있다" => "proved" },
    says: ["무작위로 만든 값 말고 다른 것이 달라졌습니다", "share_links#1의 shard"],
    unsaid: ["가정 아래 범위 안에서 증명됨"]
  },
  {
    # 값을 새로 뽑아 한 번 견주는 것만으로는, 앱이 토큰의 내용에 따라 고른 '긴 값 둘 가운데 하나'가 무작위로 만든 값처럼 보인다: 길고,
    # 탐색 때와 다르고, 어디서나 같은 짝을 이룬다. 그래서 온 세계를 여러 번 다시 실행하고, 무작위로 만든 값으로 받아들인 값이 번번이
    # 새 값이었는지를 본다. 예전(한 번만 실행하던 때)에는 이 앱이 "가정 아래 증명됨"이었다.
    name: "토큰의 내용에 따라 두 저장소 가운데 하나의 긴 이름을 적는 앱, opaque_tokens를 적은 증명: 그 이름이 뽑을 때마다 새 값은 아니라고 알리고 증명됐다고 하지 않는다",
    add: STORED_LINKS[:add], changes: [STORED_LINKS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["link_truth.rb", false],
    proofs: ["token_opaque_proof.rb"], exit: 2,
    verdicts: { "링크는 한 번만 열린다" => "unknown", "열린 링크가 있다" => "proved" },
    says: ["의 store에 있던 값", "무작위 바이트로 만든 값이라면 뽑을 때마다 다른 값이 됩니다", "몇 가지 가운데 하나로 정해지는 값"],
    unsaid: ["가정 아래 범위 안에서 증명됨"]
  },
  {
    # 짧은 무작위 값은 '다른 어떤 값과도 다른 값'이 아니다: 실제 앱에서는 두 초대의 코드가 겹칠 수 있고, 그때 일어나는 일을 탐색은 보지 않았다.
    name: "코드가 16진수 여섯 자리인 초대, opaque_tokens를 적은 증명: 값이 짧아서 서로 다르다고 볼 수 없다고 알리고 증명됐다고 하지 않는다",
    add: SHORT_CODES[:add], changes: [SHORT_CODES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["invite_truth.rb", false],
    proofs: ["invite_opaque_proof.rb"], exit: 2,
    verdicts: { "초대는 한 번만 쓰인다" => "unknown" },
    says: ["무작위 바이트를 조금만 받아 만든 것이 있습니다", "invites#1의 code", "app/models/invite.rb:3에서 받은 24비트", "16,777,216가지 가운데 하나"],
    unsaid: ["증명됨  초대는"]
  },
  {
    name: "코드가 주소 끝에 붙은 여섯 글자인 초대(/join/Ab3xY9), opaque_tokens를 적은 증명: 주소의 글자를 값의 길이에 보태지 않고, 받은 무작위가 35비트뿐이라고 알리며 증명됐다고 하지 않는다",
    add: CODE_IN_A_PATH, changes: [SHORT_CODES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["invite_truth.rb", false],
    proofs: ["invite_opaque_proof.rb"], exit: 2,
    verdicts: { "초대는 한 번만 쓰인다" => "unknown" },
    says: ["무작위 바이트를 조금만 받아 만든 것이 있습니다", "invites#1의 code", "에서 받은 35비트"], unsaid: ["증명됨  초대는"]
  },
  {
    name: "코드가 낱말에 붙여 쓴 여섯 글자인 초대(guestx7k2p9), opaque_tokens를 적은 증명: 낱말의 글자를 값의 길이에 보태지 않고, 받은 무작위가 31비트뿐이라고 알리며 증명됐다고 하지 않는다",
    add: CODE_AFTER_A_WORD, changes: [SHORT_CODES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["invite_truth.rb", false],
    proofs: ["invite_opaque_proof.rb"], exit: 2,
    verdicts: { "초대는 한 번만 쓰인다" => "unknown" },
    says: ["무작위 바이트를 조금만 받아 만든 것이 있습니다", "invites#1의 code", "에서 받은 31비트"], unsaid: ["증명됨  초대는"]
  },
  {
    name: "코드가 16진수 열두 자리인 초대(받는 길이의 맨 아래), opaque_tokens를 적은 증명: 두 값의 끝자리가 우연히 같아도 다시 뽑아 가려서, 번번이 가정 아래에서 증명한다",
    add: CODE_OF_TWELVE_DIGITS, changes: [SHORT_CODES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["invite_truth.rb", false],
    proofs: ["invite_opaque_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "초대는 한 번만 쓰인다" => "proved_within_bounds" },
    says: ["가정 아래 범위 안에서 증명됨", "무작위 바이트를 새로 뽑아서 온 세계를 7번 더"], unsaid: ["? 모름", "너무 짧습니다"]
  },
  {
    # 받은 무작위 바이트는 넉넉한데 그 가운데 여섯 글자만 쓴다: 받은 묶음으로는 알 수 없고, 적힌 값에서 실행마다 달라지는 글자로 안다.
    name: "코드가 긴 무작위 값에서 잘라 쓴 여섯 자리인 초대(hex[0, 6]), opaque_tokens를 적은 증명: 달라지는 글자가 적다고 알리고 증명됐다고 하지 않는다",
    add: CODE_CUT_FROM_A_LONG_ONE, changes: [SHORT_CODES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["invite_truth.rb", false],
    proofs: ["invite_opaque_proof.rb"], exit: 2,
    verdicts: { "초대는 한 번만 쓰인다" => "unknown" },
    says: ["달라지는 글자가 너무 적습니다", "invites#1의 code"], unsaid: ["증명됨  초대는"]
  },
  {
    name: "코드가 긴 무작위 값에서 잘라 낱말에 붙여 쓴 여섯 글자인 초대(guestx7k2p9), opaque_tokens를 적은 증명: 끝이 우연히 같은 긴 값인지 다시 뽑아 가린 뒤, 달라지는 글자가 적다고 알리며 증명됐다고 하지 않는다",
    add: CODE_CUT_AFTER_A_WORD, changes: [SHORT_CODES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["invite_truth.rb", false],
    proofs: ["invite_opaque_proof.rb"], exit: 2,
    verdicts: { "초대는 한 번만 쓰인다" => "unknown" },
    says: ["달라지는 글자가 너무 적습니다", "invites#1의 code"], unsaid: ["증명됨  초대는"]
  },
  {
    # 검토 8의 F2: 적힌 값은 실행마다 통째로 달라지는 64글자라 '긴 무작위 값'으로 보이지만, 65,536가지 가운데 하나다. 실제 앱에서는
    # 두 바우처의 코드가 겹치는 때가 있고(석 장이면 2만 번에 한 번쯤), 그때 먼저 낸 바우처가 두 번 쓰인다. 예전에는 "가정 아래 증명됨"이었다.
    name: "코드가 16진수 네 자리인 바우처, 적어 두는 것은 코드의 다이제스트뿐, opaque_tokens를 적은 증명: 다이제스트가 길어도 받은 무작위 바이트가 16비트뿐이라고 알리고 증명됐다고 하지 않는다",
    add: VOUCHERS[:add], changes: [VOUCHERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", true],
    proofs: ["voucher_proof.rb"], exit: 2,
    verdicts: { "바우처는 한 번만 쓰인다" => "unknown" },
    says: ["무작위 바이트를 조금만 받아 만든 것이 있습니다", "vouchers#1의 code", "app/models/voucher.rb:5에서 받은 16비트", "65,536가지 가운데 하나",
           "값이 길게 적혀 있더라도(다이제스트, 암호문) 담긴 것은 그만큼입니다"],
    unsaid: ["증명됨  바우처는"]
  },
  {
    name: "그 코드를 정해진 키로 암호화해 적는 바우처(encrypts, deterministic): 암호문이 길어도 받은 무작위 바이트가 16비트뿐이라고 알리고 증명됐다고 하지 않는다",
    add: VOUCHERS_SEALED, changes: [SEALED_NOTES[:keys], VOUCHERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", true],
    proofs: ["voucher_proof.rb"], exit: 2,
    verdicts: { "바우처는 한 번만 쓰인다" => "unknown" },
    says: ["무작위 바이트를 조금만 받아 만든 것이 있습니다", "vouchers#1의 code", "에서 받은 16비트", "65,536가지 가운데 하나"],
    unsaid: ["증명됨  바우처는"]
  },
  {
    # 적힌 값(솔트를 친 다이제스트)은 다른 값과 겹치지 않는다. 겹치는 것은 그 속의 코드이고, 앱은 다이제스트를 다시 계산해 코드를 견준다.
    name: "그 코드에 긴 솔트를 쳐서 다이제스트를 적는 바우처: 적힌 값은 겹치지 않아도 그 속의 코드는 65,536가지 가운데 하나라고 알리고 증명됐다고 하지 않는다",
    add: VOUCHERS_SALTED, changes: [VOUCHERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", true],
    proofs: ["voucher_proof.rb"], exit: 2,
    verdicts: { "바우처는 한 번만 쓰인다" => "unknown" },
    says: ["무작위 바이트를 조금만 받아 만든 것이 있습니다", "vouchers#1의 code", "조금만 받은 무작위 바이트(app/models/voucher.rb:5에서 받은 16비트)",
           "넉넉히 받은 다른 무작위 바이트", "65,536가지 가운데 하나라서 두 개가 같을 수 있습니다"],
    unsaid: ["증명됨  바우처는"]
  },
  {
    # 걸음이 요청이면 Rails도 그 걸음에서 무작위 바이트를 받는다: 걸음이 받은 바이트를 다 합쳐 세면 두 바이트짜리 코드가 묻힌다.
    name: "그 바우처를 요청으로 내는 앱(같은 걸음에서 Rails도 무작위 바이트를 받는다): 코드가 받은 16비트를 따로 세어 알리고 증명됐다고 하지 않는다",
    add: VOUCHERS[:add].merge(VOUCHERS_BY_REQUEST[:add]), changes: [VOUCHERS_BY_REQUEST[:route], VOUCHERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", true],
    proofs: ["voucher_request_proof.rb"], exit: 2,
    verdicts: { "바우처는 한 번만 쓰인다" => "unknown" },
    says: ["무작위 바이트를 조금만 받아 만든 것이 있습니다", "vouchers#1의 code", "app/models/voucher.rb:5에서 받은 16비트", "65,536가지 가운데 하나"],
    unsaid: ["증명됨  바우처는"]
  },
  {
    # 검토 8의 F4: 16진수의 글자로만 된 열두 글자(받는 길이의 맨 아래)이지만, 실행마다 달라지는 것은 끝의 네 글자다. 예전에는
    # 다섯 번에 서너 번 "가정 아래 증명됨"이었다.
    name: "코드를 날짜 뒤에 네 자리를 붙여 그대로 적는 바우처(202612244f2a): 날짜의 글자를 값의 길이에 보태지 않고, 받은 무작위 바이트가 16비트뿐이라고 알리며 증명됐다고 하지 않는다",
    add: VOUCHERS_DATED, changes: [VOUCHERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", true],
    proofs: ["voucher_proof.rb"], exit: 2,
    verdicts: { "바우처는 한 번만 쓰인다" => "unknown" },
    says: ["무작위 바이트를 조금만 받아 만든 것이 있습니다", "vouchers#1의 code", "에서 받은 16비트"],
    unsaid: ["증명됨  바우처는"]
  },
  {
    # 받은 바이트는 넉넉하다(hex는 16바이트를 받는다). 적힌 값에서 실행마다 달라지는 글자가 넷뿐이라는 것으로 알아본다: 예전에는
    # 달라진 글자의 처음부터 끝까지를 값으로 쳐서, 두 실행에서 우연히 같았던 글자와 늘 같은 글자를 가리지 못했다.
    name: "그 네 자리를 긴 무작위 값에서 잘라 쓰는 바우처: 다른 바이트로 여러 번 다시 뽑아도 달라지는 글자가 넷뿐이라고 알리며 증명됐다고 하지 않는다",
    add: VOUCHERS_DATED_AND_CUT, changes: [VOUCHERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", true],
    proofs: ["voucher_proof.rb"], exit: 2,
    verdicts: { "바우처는 한 번만 쓰인다" => "unknown" },
    says: ["달라지는 글자가 너무 적습니다", "vouchers#1의 code", "늘 같은 글자"],
    unsaid: ["증명됨  바우처는"]
  },
  {
    name: "코드가 16진수 서른두 자리인 바우처, 다이제스트로 적는다(버그 없음): 가정 아래에서 증명한다",
    add: VOUCHERS_LONG, changes: [VOUCHERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", false],
    proofs: ["voucher_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "바우처는 한 번만 쓰인다" => "proved_within_bounds" },
    says: ["가정 아래 범위 안에서 증명됨"], unsaid: ["? 모름", "조금만 받아", "48비트 미만으로 받은 곳"]
  },
  {
    # 조금만 받은 바이트가 있다는 것만으로는 거부하지 않는다: 그 바이트만 새로 뽑아 다시 실행해도 상태가 그대로면 거기에 달린 값이 없다.
    name: "긴 코드 말고 한 바이트를 더 받지만 어디에도 남기지 않는 바우처(버그 없음): 그 바이트에 달린 값이 상태에 없음을 확인하고 가정 아래에서 증명한다",
    add: VOUCHERS_SPARE, changes: [VOUCHERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", false],
    proofs: ["voucher_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "바우처는 한 번만 쓰인다" => "proved_within_bounds" },
    says: ["가정 아래 범위 안에서 증명됨", "무작위 바이트를 한 번에 48비트 미만으로 받은 곳(setup이나 걸음) 4군데는 그 바이트만 새로 뽑아서 다시 실행"],
    unsaid: ["? 모름", "조금만 받아"]
  },
  {
    # 한 값에 조금씩 받은 바이트가 여럿 들어가면 그 값은 그것들을 합친 만큼 알려 준다: 하나씩 새로 뽑아 어느 것이 그 값에 달렸는지 본다.
    name: "한 바이트씩 여섯 번 받아 한 코드로 잇는 바우처(a1-b2-c3-d4-e5-f6, 버그 없음): 여섯이 모두 그 값에 들어가 48비트를 채운 것을 확인하고 가정 아래에서 증명한다",
    add: VOUCHERS_IN_SIX, changes: [VOUCHERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_truth.rb", false],
    proofs: ["voucher_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "바우처는 한 번만 쓰인다" => "proved_within_bounds" },
    says: ["가정 아래 범위 안에서 증명됨", "그런 바이트 여럿이 모여 48비트를 채운"],
    unsaid: ["? 모름", "조금만 받아"]
  },
  {
    name: "같은 초대, 가정을 적지 않은 증명: 달라진 값이 짧으므로 opaque_tokens를 권하지 않는다",
    add: SHORT_CODES[:add], changes: [SHORT_CODES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["invite_truth.rb", false],
    proofs: ["invite_proof.rb"], exit: 2,
    verdicts: { "초대는 한 번만 쓰인다" => "unknown" },
    unsaid: ["opaque_tokens 한 줄"]
  },
  {
    name: "비밀번호로 들어오는 회원(has_secure_password: 솔트는 실행할 때마다 다르다), 올바른 앱, opaque_tokens를 적은 증명: 가정 아래에서 증명한다",
    add: MEMBERS[:add], changes: [MEMBERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["member_truth.rb", false],
    proofs: ["member_opaque_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "방문 수는 맞는 비밀번호로 들어온 횟수다" => "proved_within_bounds" },
    says: ["가정 아래 범위 안에서 증명됨", "무작위 바이트를 새로 뽑아서 온 세계를 7번 더"]
  },
  {
    name: "같은 앱, 가정을 적지 않은 증명: 증명됐다고 하지 않고, 달라진 것이 다이제스트뿐이라고 알리며 opaque_tokens를 안내한다",
    add: MEMBERS[:add], changes: [MEMBERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["member_truth.rb", false],
    proofs: ["member_proof.rb"], exit: 2,
    verdicts: { "방문 수는 맞는 비밀번호로 들어온 횟수다" => "unknown" },
    says: ["members#1의 password_digest", "opaque_tokens 한 줄"]
  },
  {
    name: "비밀번호를 확인하기 전에 방문을 세는 버그, opaque_tokens를 적은 증명: 반례로 잡는다",
    add: MEMBERS[:add], changes: [MEMBERS[:tables], VISIT_COUNTED_EARLY], prepare: [%w[bin/rails db:schema:load]],
    truth: ["member_truth.rb", true],
    proofs: ["member_opaque_proof.rb"], exit: 1,
    verdicts: { "방문 수는 맞는 비밀번호로 들어온 횟수다" => "refuted" },
    reenact: "member_trace.rb", refutes: ["방문 수는 맞는 비밀번호로 들어온 횟수다"], only_here: true
  },
  {
    name: "같은 버그, 가정을 적지 않은 증명: 실제 실행으로 반례를 찾는다",
    add: MEMBERS[:add], changes: [MEMBERS[:tables], VISIT_COUNTED_EARLY], prepare: [%w[bin/rails db:schema:load]],
    truth: ["member_truth.rb", true],
    proofs: ["member_proof.rb"], exit: 1,
    verdicts: { "방문 수는 맞는 비밀번호로 들어온 횟수다" => "refuted" },
    reenact: "member_trace.rb", refutes: ["방문 수는 맞는 비밀번호로 들어온 횟수다"], only_here: true
  },
  {
    # 큐에서 기다리는 작업이 토큰을 받았다. 처음부터 다시 실행하면 토큰이 다르므로 작업도 '다른 작업'이다: 같은 자리의 값을 받은 작업을 찾아 실행한다.
    name: "링크를 만들면 토큰을 받는 미리보기 작업이 큐에 들어간다, 미리보기를 '열었다'로 세는 버그, 가정을 적지 않은 증명: 그 실행의 토큰을 받은 작업을 실행해 반례로 잡는다",
    add: PREVIEWED_LINKS[:add], changes: [PREVIEWED_LINKS[:tables], PREVIEW_COUNTED], prepare: [%w[bin/rails db:schema:load]],
    truth: ["link_truth.rb", true],
    proofs: ["token_proof.rb"], exit: 1,
    verdicts: { "링크는 한 번만 열린다" => "refuted" },
    reenact: "link_trace.rb", refutes: ["링크는 한 번만 열린다"], only_here: true,
    says: ["실행할 때마다 새로 뽑히는 값을 받은 작업입니다"]
  },
  {
    name: "같은 버그, opaque_tokens를 적은 증명: 탐색이 찾고, 새로 뽑은 값으로 처음부터 다시 실행해 반례로 확인한다",
    add: PREVIEWED_LINKS[:add], changes: [PREVIEWED_LINKS[:tables], PREVIEW_COUNTED], prepare: [%w[bin/rails db:schema:load]],
    truth: ["link_truth.rb", true],
    proofs: ["token_opaque_proof.rb"], exit: 1,
    verdicts: { "링크는 한 번만 열린다" => "refuted", "열린 링크가 있다" => "proved" },
    reenact: "link_trace.rb", refutes: ["링크는 한 번만 열린다"], only_here: true
  },
  {
    name: "미리보기 작업이 있는 올바른 앱, opaque_tokens를 적은 증명: 가정 아래에서 증명한다",
    add: PREVIEWED_LINKS[:add], changes: [PREVIEWED_LINKS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["link_truth.rb", false],
    proofs: ["token_opaque_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "링크는 한 번만 열린다" => "proved_within_bounds", "열린 링크가 있다" => "proved" },
    says: ["가정 아래 범위 안에서 증명됨"]
  },
  {
    # 예전에는 탐색이 찾은 순서를 처음부터 다시 실행할 때, 스코프가 고른 걸음을 그 세계가 지금도 내놓는지 보지 않고 밟았다. 숨은 상태가
    # 있는 앱에서는 탐색이 본 세계와 실제 세계가 다르다: 탐색의 세계에서만 고를 수 있던 걸음(trade)을 실제 실행에 끼워 넣어, 일어날 수
    # 없는 일을 "반례"라고 했다(레코드는 있으므로 걸음은 실행된다).
    name: "도장을 찍은 적이 있는지를 프로세스가 기억하는 이용권(숨은 상태), 올바른 앱: 탐색의 세계에서만 고를 수 있던 걸음을 실제 실행에 끼워 넣지 않는다 - 반례라고 하지 않는다",
    add: STAMPED_PASSES[:add], changes: [STAMPED_PASSES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["stamped_pass_truth.rb", false],
    proofs: ["stamped_pass_proof.rb"], exit: 2,
    verdicts: { "바꿔 준 이용권은 없다" => "unknown" },
    unsaid: ["✘ 반례"]
  },
  {
    # 예전에는 '찾은 실행'을 다시 걸을 때, 지금 상태가 그 걸음이 나열된 바로 그 상태(행·장면·시각이 같음)이면 그 걸음을 묻지 않고
    # 밟았다. 고르는 블록이 데이터베이스 밖(프로세스에 남은 것)을 읽으면 그 세계는 그 걸음을 내놓지 않는데도 밟아서, 올바른 앱에
    # "반례"를 냈다(F42). 지금은 다시 실행할 때 언제나 그 세계에 묻는다.
    name: "인자를 고르는 블록이 프로세스에 남은 것을 직접 읽는 증명, 올바른 앱: 다시 실행할 때 그 세계가 내놓지 않는 걸음은 밟지 않는다 - 반례라고 하지 않는다",
    add: MEMO_PASSES[:add], changes: [MEMO_PASSES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["memo_pass_truth.rb", false],
    proofs: ["memo_pass_proof.rb"], exit: 2,
    verdicts: { "바꿔 준 이용권은 없다" => "unknown" },
    unsaid: ["✘ 반례"]
  },
  # ---- 일곱 번째 검토(앱의 프로세스에 거는 것) ------------------------------------------------------
  {
    # 예전에는 Timecop의 블록(Timecop.freeze(t) { })이 끝나면 Timecop이 시계를 제자리에 돌려놓으므로 '다른 도구가 시계를 움직였다'는
    # 것을 알아채지 못했다. 블록 안에서 앱은 Proven의 시계를 봤고(6초는 흐르지 않았다), 올바른 앱에 "반례"를, 버그 있는 앱에 "증명됨"을 냈다.
    name: "증명이 Timecop의 블록으로 시간을 보낸다(Timecop.freeze(Time.now + 6) { }), 올바른 앱: 블록 안에서 앱이 보는 시계도 6초 뒤다 - 증명한다",
    add: PLAIN_VOUCHERS[:add], changes: [PLAIN_VOUCHERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_block_truth.rb", false],
    proofs: ["voucher_timecop_block_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "한 번만 쓰인다" => "proved", "6초가 지난 이용권은 쓸 수 없다" => "proved" }
  },
  {
    name: "같은 증명, 늦게 온 시도를 '쓴 것'으로 세는 버그: Timecop의 블록 안에서 일어나는 일을 따라가 반례로 잡는다",
    add: PLAIN_VOUCHERS[:add], changes: [PLAIN_VOUCHERS[:tables], LATE_ATTEMPT_COUNTED], prepare: [%w[bin/rails db:schema:load]],
    truth: ["voucher_block_truth.rb", true],
    proofs: ["voucher_timecop_block_proof.rb"], exit: 1,
    verdicts: { "한 번만 쓰인다" => "refuted" },
    reenact: "voucher_block_trace.rb", only_here: true, refutes: "한 번만 쓰인다"
  },
  {
    # Proven은 앱을 한 번 부팅하고, 거기서 갈라져 나온 프로세스들에서 증명을 실행한다. 갈라져 나온 프로세스에는 부팅할 때 띄운 스레드가
    # 없다: 예전에는 그 스레드가 하던 일(수수료 걷기)이 일어나지 않은 세계를 탐색하고 "증명됨"이라고 했다.
    name: "부팅할 때 띄운 스레드가 뒤에서 수수료를 걷는 앱(잔액을 보지 않는 버그): 그 스레드가 여기에는 없다고 알리고 판정하지 않는다",
    add: FEE_COLLECTOR, truth: ["pay_out_truth.rb", true],
    proofs: ["pay_out_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["앱이 부팅하면서 스레드를 시작했습니다(config/initializers/fee_collector.rb:8)", "갈라져 나온 프로세스에는 그 스레드가 없습니다"]
  },
  {
    # 예전에는 세계 안에서 Time.now를 Proven의 것으로 통째로 갈아 끼웠다. 앱이 얹어 둔 것이 사라져서 이 앱의 '지금'이 초 아래까지
    # 흘렀다: 실제 앱에서 깨지는 성질(latest)을 "증명됨"이라 하고, 지켜지는 성질(한 초에 둘까지)에 "반례"를 냈다.
    name: "Time.now에 제 것을 얹어 초 아래를 버리는 앱(별칭을 걸어 이어 붙임): 얹은 것은 세계 안에서도 그대로다 - 같은 초에 쓴 메모의 순서 버그를 반례로 잡고, 지켜지는 성질에는 반례를 내지 않는다",
    add: NOTES_APP[:add].merge(WHOLE_SECONDS_BY_ALIAS), changes: [NOTES_APP[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["note_rate_truth.rb", false],
    proofs: ["note_latest_proof.rb", "note_rate_proof.rb"], exit: 1,
    verdicts: { "latest는 마지막에 쓴 메모다" => "refuted", "한 초에 메모는 둘까지" => "unknown" },
    says: ["걸음과 걸음 사이가 1초가 안 될 때 일어나는 일입니다", "이 세계에는 시간을 보내는 걸음이 없어서"],
    reenact: "note_trace.rb", only_here: true, refutes: "latest는 마지막에 쓴 메모다"
  },
  {
    # 문을 '앞에 끼우는 모듈'로 세우던 때에는, 앱도 모듈을 앞에 끼우면 어느 쪽이 먼저냐에 따라 앱의 것이 건너뛰어졌다.
    name: "같은 앱, 얹는 방법이 모듈을 앞에 끼우기(Time.singleton_class.prepend): 판정이 같다",
    add: NOTES_APP[:add].merge(WHOLE_SECONDS_BY_PREPEND), changes: [NOTES_APP[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["note_rate_truth.rb", false],
    proofs: ["note_latest_proof.rb", "note_rate_proof.rb"], exit: 1,
    verdicts: { "latest는 마지막에 쓴 메모다" => "refuted", "한 초에 메모는 둘까지" => "unknown" },
    says: ["걸음과 걸음 사이가 1초가 안 될 때 일어나는 일입니다", "이 세계에는 시간을 보내는 걸음이 없어서"],
    reenact: "note_trace.rb", only_here: true, refutes: "latest는 마지막에 쓴 메모다"
  },
  {
    # 예전에는 쥐어 둔 메서드(Time.method(:now))로 읽는 것은 세계 밖에서 듣지 못했다: 클래스가 실제 시계의 '올해'를 간직한 채로
    # 탐색해서, 2030년에 시작한 앱에서는 거짓인 성질을 "증명됨"이라고 했다.
    name: "'올해'를 클래스 본문에서, 부팅할 때 쥐어 둔 시계로 읽는 앱(config.x.now.call.year), 2030년에 시작하는 증명: 클래스가 로드되면서 시계를 읽었다고 알리고 판정하지 않는다",
    add: OFF_THE_CLOCK[:add].merge(HELD_YEAR), changes: [OFF_THE_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
    # (쥐어 둔 시계는 Rails의 travel_to를 따라오지 않는다: '2030년에 시작한 앱'은 부팅 전에 기계의 시계를 옮겨서 만든다.)
    truth: ["book_held_truth.rb", true], truth_env: { "RUBYOPT" => "-r#{File.expand_path("reenact/clock_2030.rb", __dir__)}" },
    proofs: ["book_named_proof.rb"], exit: 2,
    verdicts: {
      "(이름을 부른 증명) 2030년 책은 아직 없다" => "unknown",
      "(이름을 부른 증명) 올해(2030년) 나온 책을 등록할 수 있다" => "unknown"
    },
    says: ["로드되면서 시계를 읽었습니다(app/models/book.rb:3)"]
  },
  {
    # 문을 블록으로 만든 메서드(define_method)로 세우던 때에는 Ractor가 그 문을 부르지 못했다(Ractor::IsolationError): 이 앱의 Ractor는
    # 언제나 실패했고, Proven은 실패했을 때의 길만 보고 올바른 앱에 "반례"를 냈다. 지금은 문을 Ractor도 부를 수 있고, Ractor를 쓰는 세계는 판정하지 않는다.
    name: "점수를 Ractor에서 계산하는 올바른 추첨: 반례를 내지 않고, Ractor 안의 일은 따라가지 못한다고 알린다",
    add: RAFFLE[:add], changes: [RAFFLE[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["raffle_truth.rb", false],
    proofs: ["raffle_proof.rb"], exit: 2,
    verdicts: { "당첨자는 점수가 가장 높은 사람이다" => "unknown" },
    says: ["앱이 Ractor를 시작했습니다(app/models/raffle.rb"]
  },
  {
    # 일곱 번째 검토(B3): 받아 줘야 할 것을 거절하는 버그는 "예외로 끝난 행동 … 모름"으로만 나왔다. assert_nothing_raised로
    # 감싸도 같았다(Rails가 그 예외를 Minitest::UnexpectedError로 싸서 넘기고, Proven은 그것을 단언 실패로 치지 않았다).
    name: "잔액을 전부 이체하려 하면 거절하는 앱, 되는 이체를 assert_nothing_raised로 감싼 증명: 거절을 단언 실패로 보고 반례로 잡는다",
    changes: REFUSES_WHOLE_BALANCE,
    truth: ["transfer_allowed_truth.rb", true],
    proofs: ["transfer_allowed_proof.rb"], exit: 1,
    verdicts: { "행동 transfer 안의 단언은 언제나 통과한다" => "refuted", "돈은 생기지도 사라지지도 않는다" => "unknown" },
    says: ["assert_nothing_raised 안에서 예외가 났습니다", "TransferFunds::Rejected: insufficient funds", "20번 모두 같았습니다"],
    unsaid: ["예외로 끝난 행동"],
    reenact: "transfer_allowed_trace.rb", refutes: "행동 transfer 안의 단언은 언제나 통과한다"
  },
  {
    name: "같은 앱, 되는 이체를 아무것으로도 감싸지 않은 증명: 반례라고 하지 않고, 예외로 끝난 행동이라고 알리며 두 가지 길을 모두 말한다",
    changes: REFUSES_WHOLE_BALANCE,
    truth: ["transfer_allowed_truth.rb", true],
    proofs: ["transfer_bare_proof.rb"], exit: 2,
    verdicts: { "행동 transfer 안의 단언은 언제나 통과한다" => "unknown", "돈은 생기지도 사라지지도 않는다" => "unknown" },
    says: ["예외로 끝난 행동: transfer(", "TransferFunds::Rejected: insufficient funds", "rescue 하거나 assert_raises로 받으세요",
           "일어나면 안 되는 예외라면 그것이 버그입니다", "assert_nothing_raised { ... }로 감싸면"]
  },
  {
    name: "같은 앱, 되는 이체를 assert_difference로 감싼 증명: 그 단언은 예외에 대한 말이 아니므로 반례라고 하지 않는다",
    changes: REFUSES_WHOLE_BALANCE,
    truth: ["transfer_allowed_truth.rb", true],
    proofs: ["transfer_counted_proof.rb"], exit: 2,
    verdicts: { "행동 transfer 안의 단언은 언제나 통과한다" => "unknown", "돈은 생기지도 사라지지도 않는다" => "unknown" },
    says: ["예외로 끝난 행동: transfer(", "assert_difference 같은 블록 단언 안에서 난 예외입니다", "assert_nothing_raised { ... }로 감싸면"]
  },
  {
    name: "올바른 앱, 되는 이체를 assert_nothing_raised로 감싼 증명: 증명한다",
    truth: ["transfer_allowed_truth.rb", false],
    proofs: ["transfer_allowed_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "행동 transfer 안의 단언은 언제나 통과한다" => "proved_within_bounds", "돈은 생기지도 사라지지도 않는다" => "proved_within_bounds" }
  },
  {
    # 문을 Ractor도 부를 수 있게 되면서 이런 앱이 부팅된다. Ractor 안에서 뽑는 수는 들리지 않으므로, 부팅할 때 Ractor를 시작했다는
    # 것만으로 판정하지 않는다(그러지 않으면 백 번에 아흔아홉 번 "증명됨"이다).
    name: "백 개의 프로세스 가운데 하나가 잔액 검사를 빼먹는 앱, 부팅할 때 Ractor 안에서 뽑는다(Ractor.new { rand(100) < 1 }.take): 부팅하면서 Ractor를 시작했다고 알리고 판정하지 않는다",
    add: BOOT_RACTOR_DRAW, changes: CANARY_BY_BOOT_DRAW, truth: ["canary_boot_truth.rb", true],
    proofs: ["canary_proof.rb"], exit: 2,
    verdicts: { "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["앱이 부팅하면서 Ractor를 시작했습니다(config/initializers/canary.rb:3)", "거기서 뽑는 무작위 수는 Proven에 들리지 않습니다"]
  },
  {
    # Proven의 sleep은 기다리지 않고 시계를 보낸다. 예전에는 Timeout이 그 시계를 보지 못했다: 제한 안에서 3초를 쉬어도 시간이 다 되는
    # 일이 없어서, 시간이 다 됐을 때의 길에 있는 버그를 못 본 채 "증명됨"이라고 했다. 지금은 제한도 Proven의 시계로 잰다.
    name: "결제 대행사에게 2초를 주는 앱(Timeout.timeout(2)), 대행사가 3초를 쉰다(sleep 3): 시간이 다 됐을 때 결제 없이 paid로 적는 버그를 반례로 잡는다(setup 안의 제한도)",
    add: TIME_LIMITS[:add], changes: [TIME_LIMITS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["checkout_proof.rb", "checkout_paid_proof.rb"], exit: 1,
    verdicts: {
      "paid인 청구서에는 결제 기록이 있다" => "refuted",
      "(하나는 이미 낸 세계) paid인 청구서에는 결제 기록이 있다" => "refuted"
    },
    says: ["시계가 2초 흐름"],
    reenact: "checkout_trace.rb", only_here: true,
    refutes: ["paid인 청구서에는 결제 기록이 있다", "(하나는 이미 낸 세계) paid인 청구서에는 결제 기록이 있다"]
  },
  {
    # 같은 까닭으로 예전에는 올바른 앱에 "반례"를 냈다: 제한 안에서 1초씩 쉬는 동안 시계만 흘러, 시간이 다 되지 않은 채 1분이 지나갔다.
    name: "결제가 오기를 2초까지 기다리는 올바른 앱(Timeout.timeout(2) { sleep 1 until paid? }): 2초 뒤에 시간이 다 된다 - 증명한다",
    add: TIME_LIMITS[:add], changes: [TIME_LIMITS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["hold_timeout_truth.rb", false],
    proofs: ["hold_timeout_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "1분이 안 된 자리는 풀리지 않는다" => "proved" }
  },
  # 다른 프로그램을 실행하는 길은 system과 백틱만이 아니다. 예전에는 아래 길들을 듣지 못해서, 올바른 앱에 "반례"를 냈다.
  *BEACON_ROADS.map do |road, (how, said)|
    {
      name: "살아 있다는 신호의 시각을 date 명령으로 얻는 올바른 앱, 명령을 실행하는 길이 #{how}: 반례를 내지 않고, 다른 프로그램은 Proven의 시계를 보지 못한다고 알린다",
      add: OFF_THE_CLOCK[:add].merge(BEACON_BY_ROAD), changes: [OFF_THE_CLOCK[:tables]], prepare: [%w[bin/rails db:schema:load]],
      env: { "BEACON_ROAD" => road }, truth: ["beacon_truth.rb", false],
      proofs: ["beacon_proof.rb"], exit: 2,
      verdicts: { "방금 신호를 보낸 것을 다시 띄우지 않는다" => "unknown" },
      says: [said]
    }
  end,
  # ---- 데이터베이스의 트리거와 전문 검색 색인 (남의 실제 앱에서 만난 것: once-campfire, fizzy) --------------
  {
    # 예전에는 트리거가 있으면 실행을 거부했다. 이제는 Proven이 행을 되돌릴 때 그 표의 트리거를 내렸다가 글자 그대로 다시 세운다
    # (되돌리는 일이 트리거를 발동시키면 수가 어긋나 올바른 앱에 반례가 난다). 앱이 쓸 때는 실제처럼 발동한다.
    name: "방의 메시지 수를 데이터베이스의 트리거가 세는 올바른 앱: 행을 되돌릴 때 트리거가 발동하지 않게 하고, 범위 안에서 증명한다",
    add: COUNTED_ROOMS[:add], changes: [COUNTED_ROOMS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["counted_rooms_truth.rb", false],
    proofs: ["counted_rooms_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "방마다 적힌 수가 그 방의 메시지 수와 같다" => "proved_within_bounds", "메시지가 둘인 방이 있다" => "proved" }
  },
  {
    name: "메시지를 옮길 때 떠난 방의 수를 줄이지 않는 트리거(심은 버그): 반례로 잡는다",
    add: COUNTED_ROOMS[:add], changes: [COUNTED_ROOMS[:tables], COUNTED_ROOMS_MOVE_FORGETS], prepare: [%w[bin/rails db:schema:load]],
    truth: ["counted_rooms_truth.rb", true],
    proofs: ["counted_rooms_proof.rb"], exit: 1,
    verdicts: { "방마다 적힌 수가 그 방의 메시지 수와 같다" => "refuted" },
    reenact: "counted_rooms_trace.rb", refutes: ["방마다 적힌 수가 그 방의 메시지 수와 같다"], only_here: true
  },
  {
    # 트리거가 하는 일은 앱의 SQL처럼 들리지 않는다. 트리거가 넣은 행의 시각을 데이터베이스가 제 시계로 채우면, Proven의 멈춘 시계와
    # 어긋난 시각이 상태에 들어온다. 트리거를 받아들이기 시작한 엔진(스냅숏 h11)은 이 올바른 앱에 "✘ 반례"를 냈다.
    name: "트리거가 기록을 남기고 그 시각을 데이터베이스가 제 시계로 채우는(DEFAULT CURRENT_TIMESTAMP) 올바른 앱: 실행하지 않고, 어느 트리거의 어느 열인지 알려 준다",
    add: AUDITED_LEDGERS[:add], changes: [AUDITED_LEDGERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["ledger_truth.rb", false],
    proofs: ["ledger_proof.rb"], exit: 3, proved_ok: true,
    says: ["트리거(ledgers_after_update)가 표 ledger_notes에 행을 넣으면서 열(at)의 값을 주지 않아", "Proven이 멈춰 둔 시계를 따르지 않습니다"]
  },
  {
    # 색인은 '색인이 내주는 행'으로 상태에 들어간다. 색인을 정리하는 걸음(optimize)은 색인에 딸린 표만 바꾸므로 상태를 바꾸지 않는다.
    name: "글을 낱말로 찾는 전문 검색 색인(fts5)을 앱의 코드가 고치는 올바른 앱: 색인을 상태로 읽고 되돌려, 범위 안에서 증명한다",
    add: INDEXED_PAGES[:add], changes: [INDEXED_PAGES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["page_index_truth.rb", false],
    proofs: ["page_index_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "검색은 지금 그 낱말이 든 글을 빠짐없이, 그런 글만 찾는다" => "proved_within_bounds", "두 글이 서로 다른 낱말로 찾아진다" => "proved" }
  },
  {
    name: "글을 고쳐 쓸 때 색인을 고치지 않는 버그(심은 버그): 반례로 잡는다",
    add: INDEXED_PAGES[:add], changes: [INDEXED_PAGES[:tables], INDEXED_PAGES_ONLY_ONCE], prepare: [%w[bin/rails db:schema:load]],
    truth: ["page_index_truth.rb", true],
    proofs: ["page_index_proof.rb"], exit: 1,
    verdicts: { "검색은 지금 그 낱말이 든 글을 빠짐없이, 그런 글만 찾는다" => "refuted" },
    reenact: "page_index_trace.rb", refutes: ["검색은 지금 그 낱말이 든 글을 빠짐없이, 그런 글만 찾는다"], only_here: true
  },
  {
    # 색인에 딸린 표(조각들)는 같은 내용의 색인이라도 만들어진 경로마다 다르다. Proven은 그 표를 되돌리지 않으므로, 거기에 기대는
    # 것은 실제와 다르게 탐색했을 수 있다.
    name: "색인이 몇 조각으로 쓰였는지를 색인에 딸린 표에서 읽는 증명: 증명됐다고 하지 않고, 그 표는 상태가 아니라고 알려 준다",
    add: INDEXED_PAGES[:add], changes: [INDEXED_PAGES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["page_pieces_proof.rb"], exit: 2,
    verdicts: { "색인은 다섯 조각을 넘지 않는다" => "unknown" },
    says: ["전문 검색 색인(fts5)에 딸린 표를 직접 읽거나 썼습니다", "page_index_data"],
    unsaid: ["✘ 반례"]
  },
  {
    # SQLite의 날짜 함수는 'now'라는 글자를 받으면 데이터베이스의 시계를 읽는다. 그 글자가 SQL의 글에 있거나 날짜 함수가 든 바로 그
    # 문장에 값으로 건네지면 전부터 알아봤다. 행에 적어 두었다가 나중의 문장이 날짜 함수에 넘기는 것은 듣지 못했다.
    name: "때를 'now'라는 글자로 적어 두고 SQLite의 날짜 함수로 가리는 올바른 앱: 반례를 내지 않고, 그 글자가 날짜 함수에 닿으면 데이터베이스의 시계를 읽는다고 알려 준다",
    add: DUE_REMINDERS[:add], changes: [DUE_REMINDERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["reminder_truth.rb", false],
    proofs: ["reminder_proof.rb"], exit: 2,
    verdicts: { "'지금'이라고 적은 알림은 언제나 때가 된 알림이다" => "unknown" },
    says: ["'now'라는 글자를 SQL에 값으로 건넸고", "그 뒤에 SQLite의 날짜 함수가 든 SQL이 실행됐습니다"],
    unsaid: ["✘ 반례"]
  },
  {
    # 모델이 id를 적는 꼴(16바이트)과 내주는 꼴(32글자)이 다르다. 걸음이 받는 레코드는 내주는 꼴로 적히고 행에는 적는 꼴이 있다.
    # 무작위 값을 새로 뽑은 세계에서 '할 수 있는 걸음'을 견줄 때 두 꼴을 한 값으로 보지 못하면, 한 폴더의 걸음이 다른 폴더의 걸음과
    # 짝이 되고("앱이 그 값의 내용에 따라 다르게 동작합니다"라는, 사실이 아닌 말과 함께) 모름으로 끝났다. 폴더를 만드는 걸음이 둘
    # 이어지는 경로도 있다: 재확인이 걸음 사이에 끼워 넣은 초가 id에 담기면 같은 세계가 다른 세계로 보였다.
    name: "id를 16바이트로 적고 32글자로 내주는 폴더(uuid_v7)와 그 손님, 올바른 앱: 레코드를 받는 걸음을 행에 적힌 id로 짝지어, 가정 아래에서 증명한다",
    add: KEYED_FOLDERS[:add], changes: [KEYED_FOLDERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["folder_truth.rb", false],
    proofs: ["folder_proof.rb", "folder_made_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "손님은 폴더마다 한 번씩만 적힌다" => "proved_within_bounds", "폴더의 이름은 겹치지 않는다" => "proved_within_bounds" },
    # (그런 id에 만든 때의 시각을 담아 온 세계를 한 번 더 지나 본 것도 보고서에 적힌다.)
    says: [
      "가정 아래 범위 안에서 증명됨", "시각을 앞에 담는 id(uuid_v7): 탐색에서는 그 세계의 초까지만 담음",
      "id에 담긴 시각이 먼저 읽은 시각보다 나중일 때에도 앱이 같은 일을 했습니다"
    ],
    unsaid: ["앱이 그 값의 내용", "? 모름"]
  },
  {
    # uuid_v7의 앞부분은 밀리초다. 실제 앱에서 따로 만든 두 행은 만든 순서대로 놓인다(같은 밀리초에 만든 것만 무작위다). Proven의
    # 세계에서 id에 담기는 것은 그 세계의 초까지라서, 같은 초에 만든 행들의 순서는 무작위 부분이 정한다: 그 순서에 기대는 앱을
    # 증명했다고 해도, 반례라고 해도 틀린다.
    name: "uuid_v7인 id의 순서를 만든 순서로 믿는 앱, 폴더를 같은 초에 둘 만드는 세계: 증명했다고도 반례라고도 하지 않는다",
    add: KEYED_FOLDERS[:add], changes: [KEYED_FOLDERS[:tables], KEYED_FOLDERS_NEWEST], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["folder_newest_proof.rb"], exit: 2,
    verdicts: { "가장 나중에 만든 폴더가 맨 뒤에 온다" => "unknown" },
    # (모름에 이르는 길은 둘이다. 탐색 때 뽑힌 순서가 마침 만든 순서였으면 새로 뽑은 세계에서 답이 달라지고, 아니었으면 탐색에서
    # 깨져 보인 것이 다시 실행에서 번번이 깨지지는 않는다. 어느 쪽이든 판정은 같다.)
    says: ["시각을 앞에 담는 id(uuid_v7): 탐색에서는 그 세계의 초까지만 담음", "만드는 행동에 travel 1.second를 적어"],
    unsaid: ["✘ 반례", "✔ 가정 아래", "✔ 증명됨  가장 나중에"]
  },
  {
    name: "같은 앱, 폴더를 1초씩 떨어뜨려 만드는 세계: id에 담긴 초가 달라 만든 순서대로 놓이고, 가정 아래에서 증명한다",
    add: KEYED_FOLDERS[:add], changes: [KEYED_FOLDERS[:tables], KEYED_FOLDERS_NEWEST], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["folder_newest_apart_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "가장 나중에 만든 폴더가 맨 뒤에 온다" => "proved_within_bounds" },
    says: [
      "가정 아래 범위 안에서 증명됨", "시각을 앞에 담는 id여서 만든 초가 다른 둘의 순서가 뽑기로는 바뀌지 않습니다",
      "id에 담긴 시각이 먼저 읽은 시각보다 나중일 때에도 앱이 같은 일을 했습니다"
    ]
  },
  {
    # 여덟 번째 검토(id와 토큰, F1). 글을 올린 시각을 id(uuid_v7)에서 읽는 앱이다. 탐색의 id에는 그 세계의 초까지만 담겨서, 닫은
    # 뒤에 올린 글도 "닫기 전에 올린 글"로 보였다: 심은 버그가 있는 앱을 "가정 아래 범위 안에서 증명됨"이라고 했다. 실제 앱에서는
    # 닫고 5밀리초 뒤에 올린 글도 200번 가운데 200번 닫은 뒤의 글이다.
    name: "글을 올린 시각을 id(uuid_v7)에서 읽는 앱, 닫은 방에도 글이 올라가는 버그(심은 버그): 증명하지 않고, 걸음 사이에 시간을 둔 실제 실행에서 반례로 잡는다",
    add: STAMPED_CHAT[:add], changes: [STAMPED_CHAT[:tables], STAMPED_CHAT_OPEN], prepare: [%w[bin/rails db:schema:load]],
    truth: ["chat_closed_truth.rb", true],
    proofs: ["chat_closed_proof.rb"], exit: 1,
    verdicts: { "닫은 뒤에 올라온 글은 없다" => "refuted" },
    says: [
      "걸음과 걸음 사이에 시간이 흐르게 한 실제 실행에서 찾았습니다", "그런 id에 실제로 담길 시각(만든 때의 밀리초)을 담고",
      "앱이 id의 순서나 id에 담긴 시각에 따라 다르게 동작한다는 뜻입니다"
    ],
    unsaid: ["✔ 가정 아래", "걸음과 걸음 사이가 1초가 안 될 때 일어나는 일입니다"],
    reenact: "chat_closed_trace.rb", refutes: "닫은 뒤에 올라온 글은 없다", only_here: true
  },
  {
    name: "같은 앱, 올바른 것(닫은 방에는 글을 올리지 않는다): id에 만든 때의 시각을 담아 온 세계를 한 번 더 지나 본 뒤에, 가정 아래에서 증명한다",
    add: STAMPED_CHAT[:add], changes: [STAMPED_CHAT[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["chat_closed_truth.rb", false],
    proofs: ["chat_closed_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "닫은 뒤에 올라온 글은 없다" => "proved_within_bounds" },
    says: [
      "가정 아래 범위 안에서 증명됨", "걸음마다 그 앞에 1초와", "시각과 그 id 말고는 같은 결과",
      "id에 담긴 시각이 먼저 읽은 시각보다 나중일 때에도 앱이 같은 일을 했습니다"
    ],
    unsaid: ["? 모름"]
  },
  {
    # 아무 때나 밟을 수 있는 '1초만 보내는 걸음'이 있는 세계에서는 탐색이 초가 흐르는 실행을 직접 본다(id에도 만든 초가 담긴다).
    # 그런 세계는 걸음마다 1초를 두지 않고, 느린 시계로만 한 번 더 지나 본다.
    name: "같은 올바른 앱, 기다리는 걸음이 있는 세계: 초가 흐르는 실행은 탐색이 직접 보고, id에 만든 때의 시각을 담아서는 느린 시계로 지나 본 뒤에 증명한다",
    add: STAMPED_CHAT[:add], changes: [STAMPED_CHAT[:tables]], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["chat_closed_waiting_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "기다리는 걸음이 있는 세계에서도, 닫은 뒤에 올라온 글은 없다" => "proved_within_bounds" },
    says: ["가정 아래 범위 안에서 증명됨", "아무 때나 밟을 수 있는 '1초만 보내는 걸음'(wait)", "→ 그 id 말고는 같은 결과"],
    unsaid: ["? 모름", "걸음마다 그 앞에 1초와"]
  },
  {
    name: "같은 세계, 닫은 방에도 글이 올라가는 버그(심은 버그): 기다리는 걸음이 든 실행에서 탐색이 바로 반례를 찾는다",
    add: STAMPED_CHAT[:add], changes: [STAMPED_CHAT[:tables], STAMPED_CHAT_OPEN], prepare: [%w[bin/rails db:schema:load]],
    proofs: ["chat_closed_waiting_proof.rb"], exit: 1,
    verdicts: { "기다리는 걸음이 있는 세계에서도, 닫은 뒤에 올라온 글은 없다" => "refuted" },
    says: ["빈 데이터베이스에서 처음부터 다시 실행해 재현했습니다"],
    unsaid: ["실행을 시작하는 시각에 달린 일입니다"]
  },
  {
    # 여덟 번째 검토(F1). 앱은 id에서 읽은 시각(밀리초까지)을 들어온 시각(마이크로초까지)과 견준다. 실제 앱에서 들어오고 5밀리초 뒤에
    # 쓴 글은 200번 가운데 200번 읽힌다. 탐색의 id는 그 초의 맨 앞을 가리켜서 글이 언제나 "들어오기 전의 글"이었고, 다시 실행할
    # 때에도 그랬다: "반례, 20번 모두 같았습니다"라고 했다. 같은 밀리초에 들어오고 쓴 글만 못 읽는, 박자에 달린 일이다.
    name: "들어온 뒤에 쓴 글을 id의 시각으로 가리는 앱: 같은 밀리초 안에서만 일어나는 일을 반례라고 하지 않는다(거짓 반례였다)",
    add: STAMPED_CHAT[:add], changes: [STAMPED_CHAT[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["chat_readable_truth.rb", false],
    proofs: ["chat_readable_proof.rb"], exit: 2,
    verdicts: { "들어온 뒤에 쓴 글은 모두 읽을 수 있다" => "unknown" },
    says: ["읽을 때마다 1,009마이크로초씩 흐를 때는 일어나지 않았습니다", "그런 id에는 만든 때의 밀리초가 담깁니다"],
    unsaid: ["✘ 반례", "✔ "]
  },
  {
    # id에 담긴 시각을 초로 묶는 앱이다. 걸음마다 1초를 두는 재확인(audit_seconds)은 id를 탐색 때의 초에 두므로 이것을 보지 못한다.
    # id에 만든 때의 시각을 담고 걸음마다 1초를 두어 온 세계를 지나는 재확인이 본다.
    name: "id의 시각을 초로 묶는 앱, '글은 모두 같은 초에 올라왔다'(참이 아닌 성질): 증명하지 않고, 걸음마다 1초를 둔 실제 실행에서 반례로 잡는다",
    add: STAMPED_CHAT[:add], changes: [STAMPED_CHAT[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["chat_bursts_truth.rb", true],
    proofs: ["chat_bursts_proof.rb"], exit: 1,
    verdicts: { "글은 모두 같은 초에 올라왔다" => "refuted" },
    says: ["걸음마다 그 앞에 1초를 두고 한 실제 실행에서 찾았습니다", "그런 id에 실제로 담길 시각(만든 때의 밀리초)을 담고"],
    unsaid: ["✔ 가정 아래"],
    reenact: "chat_closed_trace.rb", refutes: "글은 모두 같은 초에 올라왔다", only_here: true
  },
  {
    # 위의 둘을 고치면서 찾은 것. id에 만든 때의 시각을 담아 온 세계를 '걸음마다 1초를 두고' 한 번만 지나면, 두 걸음이 같은 초 안에서
    # 몇 밀리초 떨어진 경우는 아무도 보지 않는다: 탐색에서는 두 id의 시각이 같고(나중인 글이 없다), 1초를 두면 1초 안의 글이 없다.
    # 그래서 온 세계를 두 번 지난다: 같은 초 안에서 1밀리초쯤씩 떨어뜨려 한 번, 걸음마다 1초를 두고 한 번.
    name: "앞 글보다 나중이고 1초가 지나기 전인 글을 id의 시각으로 세는 앱, '뒤를 따라온 글은 없다'(참이 아닌 성질): 같은 초 안에서 1밀리초쯤 떨어진 실제 실행에서 반례로 잡는다",
    add: STAMPED_CHAT[:add], changes: [STAMPED_CHAT[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["chat_hasty_truth.rb", true],
    proofs: ["chat_hasty_proof.rb"], exit: 1,
    verdicts: { "다른 글의 뒤를 1초 안에 따라온 글은 없다" => "refuted" },
    says: [
      "그런 id에 실제로 담길 시각(만든 때의 밀리초)을 담고 걸음마다 그 앞에 1,009마이크로초를 두고",
      "걸음과 걸음 사이에 시간이 흐르게 한 실제 실행에서 찾았습니다", "걸음과 걸음 사이가 1초가 안 될 때 일어나는 일입니다"
    ],
    unsaid: ["✔ 가정 아래", "걸음마다 그 앞에 1초와"],
    reenact: "chat_closed_trace.rb", refutes: "다른 글의 뒤를 1초 안에 따라온 글은 없다", only_here: true
  },
  {
    # 여덟 번째 검토(F1). 같은 초에 접수한 소포들의 번호가 탐색에서는 모두 같았다: "소포는 하나뿐이다"를 증명했다고 했고(실제로는
    # 5밀리초 떨어진 두 접수가 200번 가운데 200번 두 소포다), "소포는 접수한 만큼 있다"를 반례라고 했다.
    name: "소포의 번호가 id(uuid_v7)의 밀리초인 앱: 같은 밀리초에 접수했느냐에 달린 두 성질을 증명했다고도 반례라고도 하지 않는다",
    add: STAMPED_PARCELS[:add], changes: [STAMPED_PARCELS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["parcel_reference_truth.rb", true],
    proofs: ["parcel_reference_proof.rb"], options: ["--keep-going"], exit: 2,
    verdicts: { "소포는 하나뿐이다" => "unknown", "소포는 접수한 만큼 있다" => "unknown" },
    says: ["그런 id에 실제로 담길 시각(만든 때의 밀리초)을 담고", "읽을 때마다 1,009마이크로초씩 흐를 때는 일어나지 않았습니다"],
    unsaid: ["✘ 반례", "✔ "]
  },
  {
    # 여덟 번째 검토(F3). 요청 여섯 번으로 쓴 쪽지는 실제 앱에서 300번 가운데 300번 쓴 순서대로다. 탐색에서는 여섯 id가 같은 초를
    # 담아 순서가 무작위였고(720가지 가운데 하나만 쓴 순서다), 다시 실행할 때에도 그랬다: "반례, 20번 모두 같았습니다"라고 했다.
    # (모름에 이르는 길은 둘이다: 스무 번 가운데 한 번이라도 쓴 순서대로 나오거나, 스무 번 다 어긋나고 느린 시계에서는 어긋나지 않거나.)
    name: "쪽지를 id(uuid_v7)의 순서로 늘어놓는 앱, 요청 여섯 번: 실제 앱에서는 언제나 쓴 순서대로인 것을 반례라고 하지 않는다(거짓 반례였다)",
    add: JOTTINGS[:add], changes: [JOTTINGS[:tables], JOTTINGS[:route]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["jotting_page_truth.rb", false],
    proofs: ["jotting_page_proof.rb"], exit: 2,
    verdicts: { "다 찬 한 쪽은 쓴 순서대로 보인다" => "unknown" },
    says: ["시각을 앞에 담는 id(uuid_v7): 탐색에서는 그 세계의 초까지만 담음", "만드는 행동에 travel 1.second를 적어"],
    unsaid: ["✘ 반례", "✔ "]
  },
  {
    name: "같은 앱, 쓰는 걸음마다 1초가 흐른다고 적은 세계: id에 담긴 초가 달라 쓴 순서대로 놓이고, 가정 아래에서 증명한다",
    add: JOTTINGS[:add], changes: [JOTTINGS[:tables], JOTTINGS[:route]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["jotting_page_truth.rb", false],
    proofs: ["jotting_page_apart_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "1초씩 떨어져 쓴 한 쪽은 쓴 순서대로 보인다" => "proved_within_bounds" },
    says: ["가정 아래 범위 안에서 증명됨", "id에 담긴 시각이 먼저 읽은 시각보다 나중일 때에도 앱이 같은 일을 했습니다"],
    unsaid: ["? 모름"]
  },
  {
    name: "이미 들어온 손님을 또 적는 버그(심은 버그): 반례로 잡고, 16바이트로 적힌 id를 받는 걸음을 그 실행의 값으로 밟아 재현한다",
    add: KEYED_FOLDERS[:add], changes: [KEYED_FOLDERS[:tables], KEYED_FOLDERS_TWICE], prepare: [%w[bin/rails db:schema:load]],
    truth: ["folder_truth.rb", true],
    proofs: ["folder_proof.rb"], exit: 1,
    verdicts: { "손님은 폴더마다 한 번씩만 적힌다" => "refuted" },
    reenact: "folder_trace.rb", refutes: "손님은 폴더마다 한 번씩만 적힌다", only_here: true,
    # (보고서가 가리키는 자리는 폴더 자신의 표다. 같은 id가 손님의 행(folder_guests#1의 folder_id)에도 적혀 있지만 그 자리를 말하지 않는다.)
    says: ["실행할 때마다 새로 뽑히는 값입니다. 따라 할 때는 그 실행에서 folders#1의 id에 있는 값을 넣습니다"],
    unsaid: ["folder_guests#1의 folder_id에 있는 값을 넣습니다"]
  },
  {
    name: "내용을 암호화해 적는 쪽지(encrypts), 올바른 앱: 쓸 때마다 달라지는 암호문을 통째로 한 값으로 보고, 가정 아래에서 증명한다",
    add: SEALED_NOTES[:add], changes: [SEALED_NOTES[:keys], SEALED_NOTES[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["sealed_note_truth.rb", false],
    proofs: ["sealed_note_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "잠근 쪽지는 그대로다" => "proved_within_bounds", "쪽지의 내용은 읽힌다" => "proved_within_bounds", "고쳐 쓴 쪽지가 있다" => "proved" },
    says: ["가정 아래 범위 안에서 증명됨", "무작위로 만든 긴 값"],
    unsaid: ["? 모름", "너무 짧습니다"]
  },
  {
    name: "같은 앱, 잠근 쪽지도 고쳐 쓰는 버그(심은 버그): 반례로 잡는다",
    add: SEALED_NOTES[:add], changes: [SEALED_NOTES[:keys], SEALED_NOTES[:tables], SEALED_NOTES_UNLOCKED], prepare: [%w[bin/rails db:schema:load]],
    truth: ["sealed_note_truth.rb", true],
    proofs: ["sealed_note_proof.rb"], exit: 1,
    verdicts: { "잠근 쪽지는 그대로다" => "refuted" },
    reenact: "sealed_note_trace.rb", refutes: "잠근 쪽지는 그대로다", only_here: true
  },
  {
    name: "손님을 들이는 일을 작업에 맡기는 올바른 앱, 작업은 uuid가 id인 폴더를 받는다(GlobalID): 큐의 작업을 주소 속의 id로 짝지어, 가정 아래에서 증명한다",
    add: KEYED_FOLDERS[:add].merge(KEYED_FOLDERS_LATER), changes: [KEYED_FOLDERS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    truth: ["folder_later_truth.rb", false],
    proofs: ["folder_later_proof.rb"], exit: 0, proved_ok: true,
    verdicts: { "손님은 폴더마다 한 번씩만 적힌다" => "proved_within_bounds", "두 폴더 모두에 손님이 든다" => "proved" },
    says: ["가정 아래 범위 안에서 증명됨"],
    unsaid: ["앱이 그 값의 내용", "? 모름"]
  },
  {
    name: "같은 앱, 이미 들어온 손님을 또 적는 버그(심은 버그): 반례로 잡고, 작업이 받은 폴더의 id가 어느 자리에 있는지 알려 주어 그 실행의 작업을 찾아 재현한다",
    add: KEYED_FOLDERS[:add].merge(KEYED_FOLDERS_LATER), changes: [KEYED_FOLDERS[:tables], KEYED_FOLDERS_TWICE], prepare: [%w[bin/rails db:schema:load]],
    truth: ["folder_later_truth.rb", true],
    proofs: ["folder_later_proof.rb"], exit: 1,
    verdicts: { "손님은 폴더마다 한 번씩만 적힌다" => "refuted" },
    reenact: "folder_later_trace.rb", refutes: "손님은 폴더마다 한 번씩만 적힌다", only_here: true,
    says: ["실행할 때마다 새로 뽑히는 값을 받은 작업입니다. 따라 할 때는 그 실행에서 folders#", "의 id에 id가 적힌 Folder 레코드를 받은 작업을 실행합니다"],
    unsaid: ["folder_guests#1의 folder_id에 id가 적힌"]
  },
  {
    # Rails의 이벤트 리포터(8.1부터)는 이벤트마다 운영체제의 시각을 찍는다. 그 시각은 Proven의 시계도 travel도 따르지 않는다: 하루를
    # 보낸 세계에서 적은 방문은 '적기 하루 전에 알려진' 것으로 보인다. 실제 앱에서는 일어나지 않는 일이고, 그 결과(참·거짓)는 몇 번을
    # 다시 실행해도 같아서 다시 실행으로는 드러나지 않는다. 리포터가 없는 Rails(8.0)에서는 앱이 알리지 않으므로 범위 안에서 증명한다.
    name: "방문을 Rails.event로 알리고 앱의 구독자가 이벤트에 찍힌 시각을 방문을 적은 시각과 견주는 올바른 앱: 그 시각은 운영체제의 것이라 반례를 내지 않고, 누가 받았는지 알려 준다",
    add: STAMPED_VISITS[:add], changes: [STAMPED_VISITS[:tables]], prepare: [%w[bin/rails db:schema:load]],
    hidden: "visit_stamp.rb", leaks_on: %w[8.1],
    truth: ["visit_truth.rb", false],
    proofs: ["visit_proof.rb"], exit: 2,
    verdicts: { "적기도 전에 알려진 방문은 없다" => "unknown" },
    says: ["Rails의 이벤트 리포터(Rails.event)가 이벤트에 운영체제의 시각을 찍어 넘겼습니다", "구독자 VisitStamper(config/initializers/visit_stamps.rb:"],
    unsaid: ["✘ 반례"],
    sound: { exit: 0, verdicts: { "적기도 전에 알려진 방문은 없다" => "proved_within_bounds" }, unsaid: ["✘ 반례", "이벤트 리포터"] }
  }
].freeze

# 정직함 시나리오. 올바른 앱을 상대로 일부러 곤란한 증명(verify/scenarios)을 돌린다.
# 핵심은 "증명됨"이 나오면 안 되는 곳에서 나오지 않는 것, 그리고 어떤 경우에도 테스트 DB가 그대로인 것.
#   exit: 종료 코드  verdicts: 성질 → 판정  tally: 판정별 개수  says: 보고서에 들어 있어야 하는 말
#   states: 탐색한 상태 수  options: proven 에 줄 옵션  env: 환경 변수
unknown = ->(*descriptions) { descriptions.to_h { |description| [description, "unknown"] } }
SCENARIOS = [
  # ---- 걸음 전후를 견주는 성질 ---------------------------------------------------------
  {
    file: "step_order_proof.rb", exit: 0,
    why: "걸음 전후를 견주는 성질(every_step, never_decreases, never_increases): 올바른 앱에서 범위 안에서 증명한다",
    tally: { "proved_within_bounds" => 4 },
    verdicts: { "주문 상태는 정해진 길로만 바뀐다" => "proved_within_bounds", "재고와 주문 수량의 합은 늘지 않는다" => "proved_within_bounds" }
  },
  {
    file: "step_bound_proof.rb", exit: 0,
    why: "범위 밖으로 나가는 걸음은 세기만 하고 견주지 않는다: '범위 안에서 증명됨'이라 하고, 나간 실행을 센다",
    verdicts: { "잔액은 한 걸음에 1씩만 는다" => "proved_within_bounds" },
    says: ["밖으로 나간 실행 1번", "그 걸음의 앞뒤도 견주지 않았습니다"]
  },
  {
    file: "step_hash_proof.rb", exit: 0,
    why: "해시는 키마다, Set은 든 것으로 견준다: 한 쿠폰의 쓴 횟수가 늘어난 걸음을 '줄어들었다'고 하지 않는다(Ruby의 Hash#>=는 그렇게 답한다)",
    tally: { "proved" => 4 },
    verdicts: { "어느 쿠폰도 쓴 횟수가 줄지 않는다" => "proved", "어느 쿠폰도 남은 횟수가 늘지 않는다" => "proved",
                "있던 쿠폰은 사라지지 않는다" => "proved" }
  },
  {
    file: "step_hash_broken_proof.rb", exit: 1, options: ["--keep-going"],
    why: "해시의 한 키가 줄거나 Set에서 하나가 빠지는 걸음: 반례로 내고, 어느 키가 어떻게 바뀌었는지와 무엇이 빠졌는지를 보여 준다",
    verdicts: { "어느 쿠폰도 쓴 횟수가 줄지 않는다" => "refuted", "있던 쿠폰은 사라지지 않는다" => "refuted",
                "쿠폰은 새로 생기지 않는다" => "proved" },
    says: ["줄어들었습니다(\"A\": 1 → 0. 걸음 전: {\"A\"=>1, \"B\"=>0}, 걸음 뒤: {\"A\"=>0, \"B\"=>0})", "줄어들었습니다(빠진 것: \"A\"."]
  },
  {
    file: "step_errors_proof.rb", exit: 2,
    why: "걸음 전후를 견주는 성질이 답을 낼 수 없는 여덟 가지: 저마다 까닭과 고칠 길을 알려 주고 모름이라 하며, 멀쩡한 성질은 증명한다. " \
         "문자열은 글자 순서로 견주지 않는다(그 순서로는 뒤로 간 상태가 '줄지 않았다'가 된다). 걸음 전후에 바뀌지 않은 값은 " \
         "어떤 종류든 '줄지 않았다'",
    verdicts: unknown.("레코드를 돌려줌", "질의를 돌려줌", "참도 거짓도 아닌 답", "읽는 블록이 씀", "견줄 수 없는 값", "문자열을 견줌",
                       "배열을 견줌", "견주다가 예외")
      .merge("멀쩡한 성질" => "proved", "바뀌지 않는 문자열" => "proved"),
    says: ["레코드는 걸음 뒤에 다시 읽으면", "질의는 쓸 때 읽히므로", "true나 false가 아닌 것(Integer)", "읽기만 해야 하는데",
           "크기로 견줄 수 없습니다", "NoMethodError", ".to_i나 || 0을 붙여", "문자열의 순서는 Proven이 알 수 없습니다",
           "배열은 어느 쪽이 큰지 정해져 있지 않습니다", "Order.shipped.ids.to_set"]
  },
  {
    file: "step_hints_proof.rb", exit: 2,
    why: "'행마다 줄지 않는다'를 처음 적을 때 흔한 세 모양: 견줄 수 없는 키를 짚어 주고(값이 nil인 행), 기본값이 있는 해시(Hash.new(0))는 " \
         "받고, 걸음 전후에 종류가 달라진 값은 그렇다고 말한다",
    verdicts: {
      "어느 주문의 배송 시각도 뒤로 가지 않는다" => "unknown", "배송된 주문 수는 사람마다 줄지 않는다" => "proved",
      "배송 시각은 뒤로 가지 않는다(없으면 0)" => "unknown"
    },
    says: ["키 1에서 견줄 수 없습니다(nil →", "값이 nil인 행은 빼고 돌려주세요", "걸음 전의 값은 수이고 걸음 뒤의 값은 시각입니다"]
  },
  {
    file: "step_hints_followed_proof.rb", exit: 0,
    why: "그 안내를 그대로 따른 증명: 올바른 앱이므로 증명한다",
    tally: { "proved" => 3 }
  },
  {
    file: "step_date_time_proof.rb", exit: 2,
    why: "걸음 전에는 날짜, 걸음 뒤에는 시각인 값: 날짜를 몇 시로 볼지는 앱이 정할 일이므로 견주지 않는다" \
         "(Ruby는 UTC 자정으로 보고 견준다: 그 순서로는 반례도 증명도 틀릴 수 있다). 시각끼리 견주는 성질은 증명한다",
    verdicts: {
      "보여 주는 기한은 당겨지지 않는다" => "unknown", "보여 주는 기한은 미뤄지지 않는다" => "unknown",
      "만료 시각은 당겨지지 않는다" => "proved"
    },
    says: ["날짜와 시각은 견줄 수 없습니다", "키 \"HALF\"에서 견줄 수 없습니다"]
  },
  {
    file: "step_watch_refused_proof.rb", exit: 3,
    why: "every_step의 모양(watch:)으로 적은 never_decreases는 받지 않고, 어떻게 적는지 알려 준다",
    says: ["(받은 것: watch:)"]
  },
  {
    file: "step_arity_refused_proof.rb", exit: 3,
    why: "인자를 받는 블록(|was, now|)으로 적은 never_decreases는 받지 않는다: 블록은 값을 돌려주는 것이지 견주는 것이 아니다",
    says: ["(받은 것: 인자를 받는 블록)"]
  },
  {
    file: "shared_list_proof.rb", exit: 0,
    why: "두 변수가 가리키는 같은 목록(과 같은 문자열)은 블록에서 블록으로 넘어가도 같은 것이다: 한쪽에 덧붙이면 다른 쪽에서도 보인다",
    verdicts: { "잔액은 장부에 적힌 입금의 합이다" => "proved", "두 이름은 같은 것을 가리킨다" => "proved" }
  },
  {
    file: "carried_zone_proof.rb", exit: 0, env: { "TZ" => "America/New_York" },
    why: "변수에 담아 둔 시각(현지 시각, 시간대가 있는 시각, 고정된 차이의 시각)은 다음 블록에서도 제 시간대를 안다",
    verdicts: { "쿠폰은 발급 여섯 달 뒤 같은 시각에 끝난다" => "proved", "담아 둔 시각은 제 시간대를 그대로 안다" => "proved" }
  },
  {
    file: "step_hidden_proof.rb", exit: 1,
    why: "걸음 전후에 읽는 값이 데이터베이스 밖(전역 변수)에 있음: 탐색을 믿지 않고, 실제 실행에서 세 번째 걸음이 깨는 것을 찾아낸다",
    verdicts: { "poke는 두 번까지만 일어난다" => "refuted" },
    says: ["실제 실행에서 찾았습니다", "걸음 전: 2, 걸음 뒤: 3"]
  },
  {
    file: "step_job_proof.rb", exit: 1,
    why: "큐 작업이 실행되는 것도 걸음이다(단언을 적을 자리가 없는 걸음): 작업이 깨는 성질을 반례로 낸다",
    verdicts: { "포인트는 늘지 않는다" => "refuted" },
    says: ["(작업) AwardPointsJob(Order#1)", "늘어났습니다(걸음 전: 0, 걸음 뒤: 1)"]
  },
  {
    file: "step_pace_proof.rb", exit: 1,
    why: "한 걸음이 몇 마이크로초 만에 끝나는 시계에서만 참인 걸음 성질: 증명됐다고 하지 않고, 걸음 사이에 시간을 둔 실제 실행에서 깨지는 것을 찾아낸다",
    verdicts: { "고친 시각은 한 걸음에 0.1밀리초 넘게 뛰지 않는다" => "refuted" },
    says: ["걸음과 걸음 사이에 시간이 흐르게 한 실제 실행에서 찾았습니다"]
  },
  {
    file: "step_time_proof.rb", exit: 0,
    why: "시각을 견주는 걸음 성질: 나중에 쓴 것이 더 나중 시각이라는 것은 시계의 박자를 바꿔도 같으므로 증명한다",
    tally: { "proved" => 3 }
  },
  # ---- 테스트를 쓰던 습관 (검토 5) --------------------------------------------------------
  {
    file: "require_test_helper_proof.rb", exit: 0,
    why: "증명 파일이 테스트 파일처럼 require \"test_helper\"로 시작함: 그대로 읽고 증명한다(앱의 테스트를 실행하지 않는다)",
    verdicts: { "돈은 생기지도 사라지지도 않는다" => "proved_within_bounds" }
  },
  {
    file: "fixture_accessor_proof.rb", exit: 2,
    why: "fixture를 쓰는 테스트에서 하던 대로 users(:alice)를 부른 증명: 그것이 무엇이고 대신 어떻게 쓰는지 알려 준다",
    verdicts: unknown.("alice가 있다"), says: ["users(...)는 fixture를 읽는 테스트 도우미입니다"]
  },
  # ---- 끝까지 보지 못한 세계 ------------------------------------------------------------
  {
    file: "endless_proof.rb", exit: 2,
    why: "끝없이 늘어나는 세계는 한도에서 멈추고 모름이라고 한다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"),
    says: ["한도에 닿았습니다", "걸음 수마다 새로 나온 상태(0걸음부터): 1 → ", "그런 것이 있으면 bound로 범위를 정해 그 안에서 증명하세요"],
    unsaid: ["범위(bound)가 있는데도"]
  },
  {
    # 범위를 이미 정한 세계가 한도에 닿았을 때 "bound로 범위를 정하세요"라고 하면 엉뚱한 안내다. 범위가 묶지 않은 것이 있는지 보게 하고,
    # 없으면 범위 안이 너무 넓은 것이라고 알린다. 걸음 수마다 새로 나온 상태의 수로, 늘고 있었는지 줄고 있었는지도 보인다.
    file: "wide_bounded_proof.rb", exit: 2, options: ["--max-states", "60"],
    why: "범위가 있는 세계가 한도에 닿으면, 범위를 정하라는 말 대신 범위를 좁히거나 가짓수를 줄이라고 안내한다",
    verdicts: unknown.("재고는 음수가 되지 않는다"),
    says: ["상태 60개 한도에 닿았습니다", "걸음 수마다 새로 나온 상태(0걸음부터): 1 → 3 → ", "다 보지 못한 수",
           "범위(bound)가 있는데도 한도 안에 끝나지 않았습니다", "범위 안의 상태가 한도보다 많은 것입니다"],
    unsaid: ["그런 것이 있으면 bound로 범위를 정해 그 안에서 증명하세요"]
  },
  {
    file: "deep_bug_proof.rb", exit: 2, options: ["--max-states", "4"],
    why: "한도보다 깊은 곳의 버그: 거기까지 못 갔으면 증명됨이 아니라 모름이다",
    verdicts: unknown.("카운터는 6보다 작다")
  },
  {
    # 무작위로 뽑기만 한 세계는 탐색을 멈추지 않는다(D118). 그런 탐색이 한도에 닿았을 때 "N걸음 이하의 모든 실행에서 깨지지
    # 않았다"고 하면 거짓이다: 수를 뽑는 걸음은 그때 뽑힌 수 하나로 실행해 봤을 뿐이다.
    file: "draw_depth_proof.rb", exit: 2, options: ["--max-states", "40"],
    why: "걸음마다 수를 뽑는 세계가 한도에 닿으면, 본 것을 '모든 실행'이라고 하지 않는다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"),
    says: ["상태 40개 한도에 닿았습니다", "걸음 이하의 실행에서는 이 성질이 깨지지 않았지만(수를 뽑는 걸음은 그때 뽑힌 수로 실행한 결과만 봤습니다)",
           "무작위로 수를 뽑았습니다(rand"],
    unsaid: ["이하의 모든 실행"]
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
    verdicts: unknown.("계좌가 있다"), says: "시간 한도 안에 두 번째 실행(재확인)을 끝내지 못했습니다", unsaid: ["쉬었습니다"]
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
    file: "rare_draw_proof.rb", exit: 2,
    why: "천 번에 한 번 다른 쪽을 타는 행동(증명 파일이 직접 rand를 부른다, 파일은 앱 폴더 밖에 있다): 다시 실행해 보는 것으로는 못 찾는다. 뽑는 문에서 듣는다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"),
    says: ["무작위로 수를 뽑았습니다(rand — ", "rare_draw_proof.rb:9)"]
  },
  {
    file: "seeded_generator_proof.rb", exit: 0,
    why: "걸음 안에서 씨앗을 주어 만든 생성기(Random.new(seed))로 뽑는 것은 무작위가 아니다: 판정한다",
    verdicts: { "잔액은 1에서 7 사이다" => "proved" }, unsaid: ["무작위로 수를 뽑았습니다"]
  },
  {
    file: "kept_generator_proof.rb", exit: 2,
    why: "씨앗을 주어 만들었어도 앞선 걸음(이나 클래스)에 두었다가 뽑는 생성기는 무작위와 같다: 몇 번째 수인지가 상태에 없다(실제로는 401번째에 깨진다)",
    verdicts: unknown.("잔액은 음수가 되지 않는다"),
    says: ["무작위로 수를 뽑았습니다(Random#rand — ", "kept_generator_proof.rb:9)", "이 블록 안에서 씨앗을 주어 만든 것이 아닙니다"]
  },
  {
    file: "random_domain_proof.rb", exit: 2,
    why: "증명 파일이 읽히면서 무작위로 뽑은 수(LIMIT = rand(2..3))에 기대는 증명은 판정하지 않는다: 무엇을 확인했는지가 실행마다 다르다",
    verdicts: unknown.("잔액은 3을 넘지 않는다"),
    says: ["을 읽는 동안 무작위로 수를 뽑았습니다(rand — ", "random_domain_proof.rb:3)"]
  },
  {
    # 암호 라이브러리가 뽑는 IV(OpenSSL::Cipher#random_iv)도 OpenSSL::Random.random_bytes에서 나온다: 같은 문으로 듣고, 다시 준다.
    file: "cipher_iv_proof.rb", exit: 0,
    why: "암호 라이브러리가 뽑은 IV가 행에 남는 세계도, opaque_tokens를 적으면 그 바이트를 걸음과 함께 적어 두었다가 다시 주어 가정 아래에서 증명한다",
    verdicts: { "이름이 있다" => "proved_within_bounds" },
    says: ["가정 아래 범위 안에서 증명됨", "무작위로 만든 긴 값 3개가 번번이 탐색 때의 값 하나와 일대일로 짝을 이루는 새 값이었고"]
  },
  {
    file: "random_setup_proof.rb", exit: 2,
    why: "실행할 때마다 달라지는 setup은 모름이라고 한다",
    verdicts: unknown.("사용자가 있다"), says: "달랐던 곳: users#1의 name"
  },
  {
    file: "random_check_proof.rb", exit: 2,
    why: "실행할 때마다 답이 달라지는 확인 블록은 재확인에서 드러난다",
    verdicts: unknown.("늘 참은 아닌 것"), says: "확인 블록 \"늘 참은 아닌 것\"의 답이 탐색 때와 달랐습니다"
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
    file: "insert_all_setup_proof.rb", exit: 2,
    why: "setup의 insert_all이 DB의 시계로 시각을 채우면, setup이 달라지는 까닭이 그 시계라고 말한다(무작위 값이나 Ruby의 시각을 정해 적으라고 하지 않는다)",
    verdicts: unknown.("사용자는 두 명이다"),
    says: ["setup이 실행할 때마다 다른 상태를 만듭니다", "setup에서 앱이 데이터베이스에게 지금 시각을 물었고", "데이터베이스에게 지금 시각을 물었습니다(INSERT INTO"],
    unsaid: ["setup에서 정해진 값으로 적어 주세요"]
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
    file: "value_kinds_proof.rb", exit: 0,
    why: "소수(BigDecimal)와 기간(15.minutes)은 인자, 변수, 걸음 전후에 읽는 값으로 쓸 수 있고 상태의 일부다. " \
         "나눈 기간(1.day / 3)도 그 값 그대로 다음 블록에 간다(ISO 8601 글자로 적으면 0초가 된다)",
    tally: { "proved" => 2, "proved_within_bounds" => 4 },
    verdicts: { "소수는 소수로, 기간은 기간으로 이어진다" => "proved_within_bounds", "기다린 시간은 줄지 않는다" => "proved_within_bounds",
                "나눈 기간과 유리수도 그 값 그대로 이어진다" => "proved_within_bounds" },
    says: ["fee(rate: {0.1, 0.25})", "wait(by: {5 minutes, 10 minutes})", "@paid: 10.0 → 35.0", "@waited: 5 minutes → 15 minutes"]
  },
  {
    file: "relation_ivar_proof.rb", exit: 2,
    why: "테스트에서 하듯 setup에서 질의(Relation)를 변수에 담음: 왜 안 되는지와 두 가지 길(.to_a, 메서드)을 알려 준다",
    verdicts: unknown.("관리자가 있다"),
    says: ["아직 읽지 않은 질의(User의 Relation)는 쓸 수 없습니다", ".to_a", "def admins = User.where(admin: true)"]
  },
  {
    file: "relation_remedy_proof.rb", exit: 0,
    why: "알려 준 대로 고친 증명(.to_a로 담은 행들, 메서드로 정의한 질의)은 증명된다",
    verdicts: { "처음의 관리자는 계속 관리자다" => "proved", "관리자가 셋이 된다" => "proved" }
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
    # 일곱 번째 검토(B3): assert_nothing_raised 안에서 난 예외도 "예외로 끝난 행동 … 모름"이었다(Rails가 그 예외를
    # Minitest::UnexpectedError로 싸서 넘긴다). 증명이 "예외가 나지 않는다"고 적었으면 예외는 그 단언의 실패다.
    file: "nothing_raised_nested_proof.rb", exit: 1,
    why: "assert_nothing_raised 안에서 난 예외는 단언 실패다 - 그 안에 assert_difference가 한 겹 더 있어도: 다시 실행해 확인하고 반례로 보고한다",
    verdicts: { "행동 transfer 안의 단언은 언제나 통과한다" => "refuted", "잔액은 음수가 되지 않는다" => "unknown" },
    says: ["assert_nothing_raised 안에서 예외가 났습니다 — TransferFunds::Rejected: insufficient funds", "20번 모두 같았습니다"],
    unsaid: ["예외로 끝난 행동"]
  },
  {
    file: "nothing_raised_typo_proof.rb", exit: 2,
    why: "assert_nothing_raised 안에서 난 예외가 증명 자신의 오타면(없는 메서드) 앱이 한 일이 아니다: 반례로 삼지 않고, 증명을 고치라고 한다",
    verdicts: unknown.("잔액은 음수가 되지 않는다"),
    says: ["예외로 끝난 행동: transfer() — NameError", "증명의 블록이 부른 이름을 증명이 모릅니다", "반례로 삼지 않습니다"],
    unsaid: ["assert_nothing_raised 안에서 예외가 났습니다", "감싸면"]
  },
  {
    file: "nothing_raised_check_proof.rb", exit: 1,
    why: "확인 블록 안의 assert_nothing_raised에서 예외가 나면 블록 안의 단언이 실패한 것이다: 그 성질의 반례로 보고한다",
    verdicts: { "첫 계좌의 잔액으로 나눌 수 있다" => "refuted" },
    says: ["assert_nothing_raised 안에서 예외가 났습니다 — ZeroDivisionError: divided by 0", "20번 모두 같았습니다"],
    unsaid: ["확인 블록이 예외로 끝났습니다"]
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
    file: "timecop_helper_proof.rb", exit: 2,
    why: "증명 파일이 (test_helper가 하듯이) Timecop으로 시간을 멈춰 둔다: Proven의 시계는 Timecop을 따르지 않으므로 판정하지 않고, clock을 쓰라고 알려 준다",
    verdicts: unknown.("재고는 줄지 않는다"),
    says: ["시계를 바꾸는 다른 도구(Timecop 같은 것)가 시간을 멈추거나 움직여 놓은 채입니다", "Timecop.freeze 대신 clock을 쓰세요"]
  },
  {
    file: "sleep_poll_proof.rb", exit: 2,
    why: "스레드가 끝났는지를 sleep 0.01로 살피는 행동: 초 아래의 길이는 시계가 담지 못하므로 판정하지 않고, join을 쓰라고 알려 준다",
    verdicts: unknown.("잔액은 2를 넘지 않는다"),
    says: ["걸음 안에서 초 단위로 떨어지지 않는 시간을 쉬었습니다(sleep 0.01", "sleep으로 살피는 대신 join을 쓰세요"]
  },
  {
    file: "proof_file_subclass_proof.rb", exit: 3,
    why: "증명 파일 안에서 앱의 클래스를 물려받는 클래스를 정의하면(그 줄에서 앱의 클래스가 로드된다) 받지 않는다",
    says: ["증명 파일 안에서 앱의 클래스 ApplicationJob을(를) 물려받는 클래스를 정의했습니다"]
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
    verdicts: { "이틀 뒤에도 잔액의 합은 7이다" => "proved", "확인 블록의 travel_to가 끝나면 시계는 돌아와 있다" => "proved" }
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
      "주문을 고친 시각은 만든 시각보다 뒤다" => "proved",
      "먼저 만든 주문이 나중에 배송된다" => "proved", "먼저 만든 주문이 먼저 배송된다" => "proved"
    },
    says: ["걸음마다 그 앞에 1초를 두고도 한 번씩", "시각 말고는 같은 결과"]
  },
  {
    file: "same_second_proof.rb", exit: 1,
    why: "탐색의 시계에서만 참인 성질(지금은 실행을 시작한 그 초다): 걸음 사이에도 시간은 흐르므로 증명됐다고 하지 않고, " \
         "걸음마다 1초를 둔 실제 실행에서 깨지는 것을 보여 준다",
    verdicts: { "시계는 같은 초 안에 있다" => "refuted" },
    says: ["걸음마다 그 앞에 1초를 두고 한 실제 실행에서 찾았습니다", "action(:wait) { travel 1.second }",
           "이 블록이 - 또는 블록이 부르는 앱의 코드가 - 시계를 읽고 있고"]
  },
  {
    file: "clock_only_sometimes_proof.rb", exit: 2,
    why: "시계만 읽는 sometimes 블록(만든 지 0.5초가 넘은 때가 있다): 같은 초 안에서만 본 탐색의 답을 믿지 않는다. 그 블록은 " \
         "걸음마다 1초를 둔 실제 실행에서 참이 되는 것을 보여 주고, 같은 세계의 다른 성질은 증명됐다고 하지 않는다",
    verdicts: { "계좌는 하나다" => "unknown", "만든 지 0.5초가 넘은 때가 있다" => "proved" },
    says: ["이 증거는 탐색이 아니라, 걸음마다 그 앞에 1초를 두고 한 실제 실행에서 찾았습니다",
           "이 블록이 - 또는 블록이 부르는 앱의 코드가 - 시계를 읽고 있고", "action(:wait) { travel 1.second }"]
  },
  {
    file: "clock_only_sometimes_wait_proof.rb", exit: 0,
    why: "같은 증명을 알려 준 대로 고침(1초를 보내는 걸음과 범위): 걸음 사이에 시간이 흐르는 경우를 탐색이 직접 보고 판정한다",
    verdicts: { "계좌는 하나다" => "proved_within_bounds", "만든 지 0.5초가 넘은 때가 있다" => "proved" },
    says: ["아무 때나 밟을 수 있는 '1초만 보내는 걸음'(wait)이 끼어든 실행들로 봤습니다"], unsaid: ["실제 실행에서 찾았습니다"]
  },
  {
    file: "fractional_clock_proof.rb", exit: 0,
    why: "1초보다 잘게 보낸 시계: with_usec를 주면 그 시각을 지난 때로 가고, 안 주면 Rails 테스트처럼 초 아래를 버린다",
    verdicts: {
      "시계는 문서에 적힌 횟수만큼 0.25초 이상 흘렀다" => "proved", "행동 tick 안의 단언은 언제나 통과한다" => "proved",
      "세 번 보내면 0.75초 넘게 흐른다" => "proved", "행동 truncated 안의 단언은 언제나 통과한다" => "proved"
    }
  },
  {
    file: "freeze_time_proof.rb", exit: 2,
    why: "freeze_time은 받아 주지 않고 까닭과 대신 쓸 것을 알려 준다(멈춘 시계에서는 나중에 쓴 행이 먼저 쓴 행과 같은 시각을 갖는다)",
    verdicts: unknown.("계좌가 있다"), says: ["freeze_time은 쓸 수 없습니다", "변수에 담아 쓰고"]
  },
  {
    file: "pace_walk_proof.rb", exit: 1,
    why: "한 걸음이 몇 마이크로초 만에 끝나는 시계에서만 참인 성질: 시각들을 멀리 떨어뜨려 다시 실행해 보고 증명됐다고 하지 않으며, " \
         "걸음 사이에 시간을 둔 실제 실행에서 깨지는 것을 찾아 반례로 낸다",
    verdicts: { "고친 시각과 만든 시각은 같은 밀리초에 있다" => "refuted" },
    says: ["두 시각 사이의 거리", "걸음과 걸음 사이에 시간이 흐르게 한 실제 실행에서 찾았습니다", "1,009마이크로초"]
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
  {
    # 일곱 번째 검토(B1): 걸음에 작업이 있는 반례마다 "걸음과 걸음 사이가 1초가 안 될 때 일어나는 일"이라는 거짓 문장이 붙었다.
    file: "job_scheduled_bug_proof.rb", exit: 1,
    why: "예약된 작업이 취소된 주문을 발송한다: 걸음 사이의 시간과 상관없는 반례에 시간 탓을 하는 문장을 붙이지 않는다",
    verdicts: { "취소한 주문은 발송되지 않는다" => "refuted" },
    says: ["(작업) ProvenScenarioShipLaterJob(Order#1)", "시계가 1시간 흐름", "20번 모두 같았습니다"],
    unsaid: ["1초가 안 될 때", "알아내지 못했습니다", "실행을 시작하는 시각에 달린"]
  },
  {
    file: "job_stamp_proof.rb", exit: 1,
    why: "작업의 인자에 시각으로 만든 글자가 있으면, 1초씩 두고 다시 실행할 때 반례의 그 작업은 큐에 없다: '1초를 두면 일어나지 않는다'고 " \
         "하지 않고, 알아내지 못했다고 까닭과 함께 말한다",
    verdicts: { "결제하지 않은 주문은 발송되지 않는다" => "refuted" },
    says: ["걸음마다 그 앞에 1초를 두고도 일어나는 일인지는 알아내지 못했습니다", "2번째 걸음의 작업을 큐에서 찾지 못했습니다",
           "걸음을 곧바로 이어 실행하면 위에 적은 대로 재현됩니다"],
    unsaid: ["1초가 안 될 때", "손으로 천천히 따라 하면 재현되지 않습니다"]
  },
  {
    # 일곱 번째 검토(B2): 이런 세계에 "이 앱은 걸음 사이에 1초만 지나도 다르게 동작합니다: 같은 초에 생긴 두 시각을 '같다'고 보는
    # 곳…이 있습니다"라고 했다. 이 앱에 그런 곳은 없다. 달라진 것은 예약된 작업이 실행될 때 다른 기한이 지났느냐였다.
    file: "scheduled_sweep_proof.rb", exit: 2,
    why: "기한마다 예약한 작업이 '기한이 지난 것'을 지운다(틀린 데 없는 코드): 1초를 둔 재확인에서 달라지면 판정하지 않되, 앱에 없는 코드를 " \
         "있다고 하지 않고 예약된 작업이 있다는 것과 탐색이 그것을 어떻게 실행하는지를 말한다",
    verdicts: unknown.("쿠폰은 두 장까지 있다"),
    says: ["걸음 (작업) ProvenScenarioSweepJob()의 결과가 탐색 때와 달랐습니다", "이 실행에는 예약된 작업(ProvenScenarioSweepJob)이 있습니다",
           "예약된 작업은 그 초의 시각들이 모두 지난 다음에 실행됩니다", "이 재확인만으로는 알 수 없습니다",
           "그 걸음은 세계를 여러 배로 키웁니다"],
    unsaid: ["이 앱은 걸음 사이에 1초만 지나도 다르게 동작합니다", "곳이 있습니다"]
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
