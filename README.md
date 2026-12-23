# Proven

Rails 앱에서 **"언제나 참이어야 하는 것"** 을 Ruby로 적으면, 가능한 모든 경우에 참인지 증명하거나 깨지는 사례를 보여 주는 gem입니다.
테스트를 쓰듯 쓰면 됩니다. Formal verification을 몰라도 됩니다.

```ruby
# test/proofs/transfer_proof.rb
# 계좌 이체: 돈은 어디서 생기지도 사라지지도 않고, 잔액은 음수가 되지 않는다.
class TransferProof < Proven::Proof
  setup do
    alice = User.create!(name: "alice")
    bob = User.create!(name: "bob")
    Account.create!(user: alice, balance: 5)
    Account.create!(user: bob, balance: 2)
  end

  action :transfer, from: Account, to: Account, amount: -1..8 do |from:, to:, amount:|
    TransferFunds.call(source: from, destination: to, amount: amount)
  rescue TransferFunds::Rejected
    # 거절은 정상 동작입니다.
  end

  # 이체 기록(transfers)은 끝없이 쌓이므로, 기록이 3건 이하인 동안만 살펴봅니다.
  bound "이체 기록은 3건까지" do
    Transfer.count <= 3
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end

  always "돈은 생기지도 사라지지도 않는다" do
    Account.sum(:balance) == 7
  end

  sometimes "이체가 실제로 일어난다" do
    Transfer.exists?
  end
end
```

```
$ bundle exec proven
TransferProof  test/proofs/transfer_proof.rb
  세계   시작: accounts 2행, users 2행
         행동: transfer(from: 모든 Account, to: 모든 Account, amount: -1..8)
         범위: "이체 기록은 3건까지"인 상태만
         시계: 2026-12-22 21:52:38 UTC에 멈춰 있음
  탐색   상태 400개, 실행 16,000번, 가장 긴 경로 3걸음. 더 갈 곳이 없을 때까지 모두 실행함
         범위 "이체 기록은 3건까지" 밖으로 나간 실행 2,401번은 거기서 멈춤 → 범위 밖 상태에서는 아무것도 확인하지 않았습니다
         재확인: 새 프로세스에서 모든 실행을 다른 순서로 다시(16,000번), 모든 확인을 다시(3,603번) → 모두 처음과 같은 결과
                 그중 12걸음은 걸음마다 새로 띄운 프로세스에서 한 번 더 → 같은 결과
         걸린 시간 73.7초

  ✔ 범위 안에서 증명됨  잔액은 음수가 되지 않는다  test/proofs/transfer_proof.rb:21
  ✔ 범위 안에서 증명됨  돈은 생기지도 사라지지도 않는다  test/proofs/transfer_proof.rb:25
  ✔ 증명됨  (일어날 수 있다) 이체가 실제로 일어난다  test/proofs/transfer_proof.rb:29
      빈 데이터베이스에서 처음부터 다시 실행해 재현했습니다:
        1. transfer(from: Account#1, to: Account#2, amount: 1)
             accounts#1  balance: 5 → 4
             accounts#2  balance: 2 → 3
             + transfers#1  source_id: 1, destination_id: 2, amount: 1
      이 상태에서 참이 됩니다.

요약: 증명됨 1, 범위 안에서 증명됨 2, 반례 0, 모름 0
```

테스트는 여러분이 고른 몇 가지 경우를 확인합니다. Proven은 위에 적힌 세계에서 **일어날 수 있는 모든 경우** 를 실제 앱 코드로 실행합니다 —
어느 계좌에서 어느 계좌로, 얼마를, 어떤 순서로 보내든. 이 문서의 출력은 모두 이 저장소의 실제 Rails 8 앱(`verify/app`)에서 나온 그대로입니다.

- Rails 8.0 이상, Ruby 3.2 이상. 지금은 SQLite만 지원합니다.
- 변경할 때마다 실제 Rails 8.0 / 8.1 앱으로 검증합니다(`bin/verify`, 아래 "개발" 참고).

## 정직함에 대한 약속

- **증명하지 못한 것을 증명했다고 말하지 않습니다.** 끝까지 보지 못했거나, 같은 실행이 다른 결과를 냈거나, Proven이 따라갈 수 없는 것이
  섞여 있으면 답은 "모름"이고, 이유를 적습니다.
- **재현되지 않는 것을 반례라고 하지 않습니다.** 모든 반례는 아무것도 실행한 적 없는 새 프로세스가 빈 데이터베이스에서 처음부터 다시 실행해 확인한 것입니다.
  적힌 걸음을 그대로 따라 하면 여러분의 앱에서 같은 일이 일어납니다.
- **앱의 동작을 바꾸지 않습니다.** 앱의 코드·설정·클래스를 고치거나 덮어쓰지 않습니다. test 환경에서만 실행하고(다른 환경은 부팅하지도 않습니다),
  테스트 DB는 끝나면 — 중간에 죽더라도 — 실행 전 내용 그대로 되돌립니다.

## 설치와 실행

```ruby
# Gemfile
group :development, :test do
  gem "proven"
end
```

증명은 `test/proofs/**/*_proof.rb`(또는 `spec/proofs/`, `proofs/`)에 둡니다.

```
bundle exec proven                              # 모든 증명
bundle exec proven test/proofs/order_proof.rb   # 파일이나 디렉터리를 골라서
bundle exec proven --only Transfer              # 이름에 Transfer가 들어간 증명만
bundle exec proven --keep-going                 # 반례가 나와도 멈추지 않고 세계를 끝까지
bundle exec proven --json tmp/proven.json       # 같은 내용을 JSON으로도
bundle exec proven --max-states 50000 --max-seconds 600
```

종료 코드는 CI에서 그대로 쓸 수 있습니다.

| 코드 | 뜻 |
| --- | --- |
| 0 | 물은 것이 전부 증명됨(또는 범위 안에서 증명됨) |
| 1 | 재현된 반례가 하나라도 있음 |
| 2 | 반례는 없지만 판정하지 못한 것이 있음(모름) |
| 3 | 실행하지 못했거나 끝내지 못함 — 판정 없음 |
| 130 | Ctrl-C로 중단 — 판정 없음 |

## 증명 쓰기

증명은 작은 **세계** 를 적는 일입니다: 어떻게 시작하고(`setup`), 무슨 일이 일어날 수 있고(`action`), 무엇이 언제나 참이어야 하는가(`always`).
블록 안에서는 Rails 테스트에서 쓰던 것을 그대로 쓸 수 있습니다: Minitest 단언, `assert_difference`, `get`/`post`와 `assert_response`,
`assert_enqueued_with`, `assert_enqueued_emails`, `travel` …

### `setup` — 세계의 시작

빈 데이터베이스에서 실행됩니다. 테스트의 `setup`과 같습니다(픽스처는 불러오지 않습니다. 세계의 시작은 여기에 전부 보여야 합니다).

```ruby
setup do
  @buyer = User.create!(name: "buyer")
  Product.create!(name: "Mug", stock: 2, price: 1200)
end
```

### `action` — 일어날 수 있는 일

이름, 인자가 가질 수 있는 값, 그리고 실제로 앱을 부르는 블록입니다. Proven은 닿을 수 있는 모든 상태에서 모든 인자 조합으로 블록을 실행합니다.

```ruby
action :place, product: Product, quantity: 0..3 do |product:, quantity:|
  Order.place!(user: @buyer, product: product, quantity: quantity)
rescue Order::OutOfStock, ActiveRecord::RecordInvalid
  # 거절될 수 있습니다.
end
```

| 인자에 적는 것 | 뜻 |
| --- | --- |
| `Account` | 그 순간 DB에 있는 모든 계좌 |
| `Order.where(status: "paid")` | 그 순간 조건에 맞는 주문 |
| `0..3`, `[true, false]`, `%w[a b]` | 적힌 값 전부 |
| `->(product:) { 1..product.stock }` | 그 순간 계산한 값(앞선 인자를 받을 수 있음) |

일어나도 되는 예외는 블록 안에서 `rescue` 하세요. **예상하지 못한 예외로 끝나는 행동은 "문제"로 보고되고, 판정은 "모름"이 됩니다.**
(오타 하나로 모든 행동이 `NoMethodError`를 내면 세계가 움직이지 않아 무엇이든 참이 되기 때문입니다.)

행동 안에서는 테스트처럼 요청을 보내고 단언할 수 있습니다. **행동 안의 단언은 그 자체로 "언제나 통과해야 하는 성질"** 이고,
보고서에 "행동 read 안의 단언은 언제나 통과한다"로 나옵니다.

```ruby
action :read, reader: User, document: Document do |reader:, document:|
  post session_path, params: { name: reader.name }
  get document_path(document)
  if reader.admin? || reader == document.owner || !document.confidential?
    assert_response :success
  else
    assert_response :not_found
  end
end
```

### `always` — 언제나 참이어야 하는 것

닿을 수 있는 모든 상태에서 블록이 `true`를 돌려줘야 합니다.

```ruby
always "재고는 음수가 되지 않는다" do
  Product.where("stock < 0").none?
end
```

확인 블록(`always`, `sometimes`, `bound`)에는 규칙이 둘 있습니다.

- **정확히 `true`나 `false`를 돌려줍니다.** `Order.where(...)`나 `count`처럼 "참 같은 값"은 답으로 받지 않습니다(`.none?`, `== 0`처럼 끝맺어 주세요).
  블록 안에서 단언을 써도 됩니다. 실패한 단언은 `false`입니다.
- **보기만 합니다.** DB에 쓰거나, 작업을 큐에 넣거나, 시계를 움직이거나, 변수를 바꾸면 답으로 치지 않고 "모름"이 됩니다. `get` 요청으로 화면을 확인하는 것은 됩니다.

### `sometimes` — 일어날 수 있어야 하는 것

적어도 한 상태에서 참이어야 합니다. 세계가 너무 좁아서 `always`가 공허하게 참이 되는 일을 막아 줍니다.

```ruby
sometimes "주문이 배송까지 간다" do
  Order.shipped.exists?
end
```

### `bound` — 세계의 한계

행이 끝없이 쌓이는 표가 있으면 세계에 끝이 없습니다. `bound`로 살펴볼 범위를 정합니다. 블록이 거짓인 상태에서는 아무것도 확인하지 않고, 거기서 더 나아가지도 않습니다.

```ruby
bound "이체 기록은 3건까지" do
  Transfer.count <= 3
end
```

`bound`에 잘린 실행이 하나라도 있으면 판정은 "증명됨"이 아니라 **"범위 안에서 증명됨"** 이고, 몇 번이 잘렸는지 함께 나옵니다.

### 걸음에서 걸음으로 이어지는 것

Rails 테스트에서 한 줄에서 다음 줄로 이어지는 것은 여기서도 한 걸음에서 다음 걸음으로 이어지고, **상태의 일부로 칩니다.**

- **인스턴스 변수.** `setup`이나 행동에서 `@me = user`라고 적으면 다음 걸음과 확인 블록에서 그 값을 봅니다. 레코드는 "어느 표의 몇 번"으로 기억했다가
  쓸 때 다시 읽습니다.
- **브라우저.** `post session_path`로 로그인하면 그 쿠키가 다음 걸음으로 이어집니다. 로그인한 상태와 로그아웃한 상태는 서로 다른 상태입니다.
- **로캘과 시간대.** `I18n.locale`, `Time.zone`을 바꾼 채 끝나면 그것도 이어집니다.

```ruby
action :log_in, user: User do |user:|
  post session_path, params: { name: user.name }
  @me = user
end

always "로그인한 사람만 문서 목록을 받는다" do
  get documents_path
  response.status == (@me ? 200 : 401)
end
```

이어지지 않는 것: 지역 변수, 그리고 `Current`(Rails가 요청마다 비우는 것이므로 `setup`이 `Current`에 값을 남기면 정의 오류로 알려 줍니다).

### 나중에 실행되는 작업(Active Job)과 메일

행동이 작업을 큐에 넣으면(`perform_later`, `deliver_later`), Proven은 그 작업을 **"나중에 언제든 실행될 수 있는 걸음"** 으로 봅니다.
결제 직후에 실행되는 경우도, 주문이 취소된 뒤에야 실행되는 경우도 전부 살펴봅니다. 보고서에는 `(작업) AwardPointsJob(Order#1)`로 나옵니다.
예약된 작업(`set(wait: 1.hour)`)을 실행할 때는 시계를 그 예약 시각으로 옮깁니다.

- 확인 블록에서 `pending_jobs`로 지금 기다리는 작업을 볼 수 있습니다. "작업이 다 끝난 상태에서만" 성립하는 성질은
  `pending_jobs.any? || 합계가_맞는다?`처럼 적습니다.
- 메일은 보내는 행동 안에서 단언합니다. `deliver_later`로 보내는 메일은 `assert_enqueued_emails 1 do ... end`로(배달은 큐 작업이라 나중의 걸음이
  됩니다), `deliver_now`로 보내는 메일은 `assert_emails 1 do ... end`로. 보낸 메일의 목록은 지나간 일의 기록이지 상태가 아니어서, 확인 블록에서는
  볼 수 없습니다.
- **작업을 그 자리에서 실행하는 테스트 도우미는 쓰지 마세요**: `perform_enqueued_jobs`, `assert_performed_jobs`, `assert_performed_with`,
  그리고 `deliver_later` 메일을 감싼 `assert_emails`. 테스트에서는 흔한 관용구지만, 증명에서는 "그 작업이 나중에 실행되는 경우"를 세계에서 지워 버립니다.
  쓰면 그 증명은 "모름"이고, 이유를 알려 줍니다. 큐를 비우는 `clear_enqueued_jobs`도 같습니다. 기다리는 작업은 Proven이 걸음으로 실행합니다.
- test 큐 어댑터(Rails의 기본)가 받은 작업만 탐색합니다. `:inline`이나 실제 큐로 간 작업이 있으면 "모름"입니다.

### 시각

시계는 멈춰 있습니다(기본: 실행을 시작한 시각, `clock Time.utc(2030, 1, 1)`로 정할 수 있음). 시간은 `setup`과 행동이 `travel 1.day`, `travel_to time`으로
움직일 때만 흐르고, 움직인 시계도 상태의 일부입니다. "기한이 지난 뒤"를 보고 싶으면 시간을 보내는 행동을 적습니다.

```ruby
action :wait_a_day do
  travel 1.day
end
```

만든 시각으로 줄을 세우는 코드(`order(:created_at)`)를 확인할 때는 조심할 것이 있습니다. 시계가 멈춰 있어서, 실제로는 서로 다른 시각에 만들어질 행들이
같은 시각을 갖습니다. Proven은 그런 줄 세우기를 알아채고 "모름"이라고 답하며, 행을 만드는 행동을 `travel 1.second`로 시작하라고 알려 줍니다.

### 그 밖에

```ruby
budget states: 50_000, seconds: 600   # 이만큼 보고도 끝나지 않으면 멈추고 "모름" (기본 20,000개 / 300초)
clock Time.utc(2030, 1, 1)            # 시계가 멈춰 있을 시각
```

## 판정 읽기

| 판정 | 뜻 |
| --- | --- |
| ✔ **증명됨** | 적은 세계에서 닿을 수 있는 모든 상태를 실제로 만들어 확인했고, 전부 참이었습니다. |
| ✔ **범위 안에서 증명됨** | `bound` 안에서는 위와 같습니다. 범위 밖은 아무것도 확인하지 않았습니다. |
| ✘ **반례** | 깨지는 실행을 찾았고, 새 프로세스가 빈 DB에서 처음부터 다시 실행해 재현했습니다. |
| ? **모름** | 위 어느 것도 확정하지 못했습니다. 이유를 함께 적습니다. |

`sometimes`는 실제로 일어나는 실행을 재현하면 "증명됨", 끝까지 본 세계 어디에서도 일어나지 않으면 "거짓"(종료 코드 1)입니다.
판정에는 언제나 **무엇에 대한 말인지** 가 함께 찍힙니다(출력의 "세계"와 "탐색").

버그가 있으면 이렇게 나옵니다. 주문을 결제하면 포인트 적립 작업이 큐에 들어가는 앱에서, 작업이 "주문이 아직 유효한가"를 다시 확인하는 한 줄을 지웠을 때입니다.

```ruby
always "취소된 주문에는 적립 기록이 없다" do
  Order.cancelled.where.not(points_awarded_at: nil).none?
end
```

```
OrderProof  test/proofs/order_proof.rb
  세계   시작: products 1행, users 1행
         행동: place(product: 모든 Product, quantity: 0..3)
               pay(order: 모든 Order)
               ship(order: 모든 Order)
               cancel(order: 모든 Order)
         작업: AwardPointsJob — 큐에 들어간 뒤 언제든, 다른 걸음들 사이 어느 순서로든 실행될 수 있다고 봄
         범위: "주문은 3건까지"인 상태만
         시계: 2026-12-22 21:52:15 UTC에 멈춰 있음
  탐색   상태 36개, 실행 116번, 가장 긴 경로 4걸음. 중간에 멈춤(반례가 나와서 탐색을 멈췄습니다(끝까지 보려면 --keep-going))
         걸린 시간 1.9초

  ...
  ✘ 반례  취소된 주문에는 적립 기록이 없다  test/proofs/order_proof.rb:56
      빈 데이터베이스에서 처음부터 다시 실행해 재현했습니다:
        1. place(product: Product#1, quantity: 1)
             + orders#1  user_id: 1, product_id: 1, quantity: 1, status: "pending"
             products#1  stock: 2 → 1
        2. pay(order: Order#1)
             orders#1  status: "pending" → "paid"
             큐  + AwardPointsJob(Order#1)
        3. cancel(order: Order#1)
             orders#1  status: "paid" → "cancelled"
             products#1  stock: 1 → 2
        4. (작업) AwardPointsJob(Order#1)
             orders#1  points_awarded_at: nil → "2026-12-22 21:52:15"
             users#1  points: 0 → 1
      여기서 깨짐: 블록이 false를 돌려주었습니다
  ...

요약: 증명됨 3, 범위 안에서 증명됨 0, 반례 1, 모름 5
```

결제하고, 작업이 실행되기 전에 취소하면, 뒤늦게 실행된 작업이 취소된 주문에 포인트를 줍니다. 각 걸음 아래에는 그 걸음이 DB와 큐와 브라우저에서 바꾼 것이
그대로 나옵니다. 반례가 나오면 탐색을 멈추므로 다른 성질들은 "모름"(거기까지는 깨지지 않았음)으로 나옵니다. `--keep-going`을 주면 끝까지 봅니다.

## "증명됨"의 정확한 뜻

Proven은 수식으로 추론하지 않습니다. **세계의 모든 경우를 실제 앱 코드로 실행합니다.**

1. 빈 DB에서 `setup`을 실행한 것이 시작 상태입니다.
2. 그 상태에서 모든 걸음(모든 행동 × 모든 인자 조합, 기다리는 작업의 실행)을 실행합니다. 처음 보는 상태가 나오면 거기서도 똑같이 합니다.
   걸음과 걸음 사이에는 Proven이 자기 연결로 DB를 그 상태로 되돌립니다.
3. 더 이상 새 상태가 나오지 않으면 세계의 모든 상태를 본 것입니다. 그 모든 상태에서 `always`를 확인했습니다.
4. 그다음 **다시 확인합니다(재확인).** 하나라도 처음과 다르면(무작위 값, 프로세스에 남는 상태) "모름"입니다.
   - 아무것도 실행한 적 없는 새 프로세스에서 모든 실행과 모든 확인을 반대 순서로 한 번 더 합니다. 걸음의 결과는 끝난 방식, 도착한 상태,
     실행된 단언의 수, **요청마다 받은 응답 코드와 리다이렉트 위치** 까지 같아야 합니다.
   - 브라우저에 세션이 있는 세계라면, 모든 상태에서 **세션 id와 CSRF 토큰만 새로 뽑힌 브라우저** 로도 모든 걸음을 실행합니다.
   - **상태마다 프로세스를 새로 띄워** 그 상태에서 확인을 다시 묻고, 거기서 나가는 걸음을 전부 실행합니다(상태 24개까지는 모든 상태에서,
     더 큰 세계는 24개에 나머지의 50분의 1을 더해 고르게 뽑습니다).
5. 반례와 `sometimes`의 증거는 또 다른 새 프로세스가 빈 DB에서 처음부터 — 중간에 아무것도 되돌리지 않고 — 다시 실행해 확인합니다.

**상태** 란 설정된 모든 데이터베이스의 모든 표의 모든 행, 다음에 발급될 id, 시계, 그리고 걸음에서 걸음으로 이어지는 것(기다리는 작업, 증명의 변수,
브라우저의 쿠키, 로캘과 시간대)입니다. 두 상태가 같다는 것은 이것이 전부 같다는 뜻입니다.

그래서 "증명됨"은 다음에 대한 말입니다.

- **적은 세계에 대해서만.** `amount: -1..8`로 증명한 것은 그 값들에 대한 증명입니다. 9는 보지 않았습니다. 세계에 없는 행동(관리자의 수동 수정,
  다른 경로의 코드)도 보지 않았습니다.
- **한 번에 한 가지 일만 일어나는 세계.** 걸음은 하나씩 실행됩니다. 두 요청이 동시에 들어와 서로 끼어드는 경우(경쟁 상태)는 보지 않습니다.
  작업은 "언제 실행되느냐"의 모든 순서를 보지만, 작업끼리 동시에 도는 경우는 보지 않습니다.
- **멈춘 시계.** 시간은 `travel`로 움직일 때만 흐릅니다.
- **DB와 위에 적은 것이 상태의 전부인 앱.** 프로세스 안에 남는 것(메모이제이션, 클래스 변수)은 상태로 잡지 않고 **찾습니다** — 4번의 방법으로.
  찾는 것이지 없다고 증명하는 것이 아닙니다: 큰 세계에서 뽑히지 않은 상태에서만, 또는 여러 걸음이 이어져야만 드러나는 숨은 상태는 지나칠 수 있습니다.
  파일, 외부 서비스, 실제 메일 발송은 보지 않습니다.
- **세션 쿠키 안의 `session_id`와 CSRF 토큰은 "어느 값이든 같다"고 봅니다.** 무작위로 뽑히는 값이라 그대로 상태에 넣으면 로그인이 있는 세계는 끝나지 않습니다.
  앱이 그 값을 표에 적어 두거나 적어 둔 것과 비교한다면 이 가정이 틀리는데, 4번의 "새로 뽑힌 브라우저"가 그것을 찾습니다. 찾으면 증명됐다고 하지 않고 실제 실행을 해 봅니다.
- **앱이 스레드를 띄우지 않는 세계.** 블록 안에서 앱(이나 증명)이 스레드를 시작하면 — 블록 안에서 끝나더라도 — 판정하지 않고 어디서 시작됐는지 알려 줍니다.
  나중에 할 일은 Active Job으로 넣으면 "나중에 실행되는 걸음"으로 확인됩니다.
- **test 환경의 앱.** 운영 환경에서만 다른 설정은 보지 않습니다.

## 앱에 숨은 상태가 있을 때

탐색은 "같은 상태에서 같은 걸음은 같은 일을 한다"는 전제 위에 서 있습니다. 앱이 프로세스 안에 무언가를 남기면(메모이제이션, 클래스 변수, 메모리 캐시)
그 전제가 깨집니다. Proven은 그것을 알아채면 증명을 포기하고, 대신 **실제 실행을 하나씩 해 봅니다**: 짧은 실행부터, 각각 아무것도 실행한 적 없는 새 프로세스에서,
빈 데이터베이스로, 중간에 아무것도 되돌리지 않고. 거기서 깨지는 실행이 나오면 그것이 반례입니다.

아래는 `Current`에 `@admin ||= user&.admin?` 같은 메모를 둔 앱입니다(Rails 8.0). 관리자가 요청을 보낸 뒤, 같은 프로세스가 받는 다음 요청이 관리자 권한을 얻습니다.
어느 한 요청만 보는 테스트로는 보이지 않는 버그입니다.

```
CurrentMemoProof  test/proofs/current_memo_proof.rb
  세계   시작: orders 1행, products 1행, users 2행
         행동: ship(actor: 모든 User, order: 모든 Order)
         시계: 2026-12-22 21:54:36 UTC에 멈춰 있음
  탐색   상태 3개, 실행 3번, 가장 긴 경로 1걸음. 중간에 멈춤(반례가 나와서 탐색을 멈췄습니다(끝까지 보려면 --keep-going))
         실제 실행: 탐색이 본 것을 믿을 수 없어, 실행 5개를 짧은 것부터 각각 새 프로세스에서 빈 데이터베이스로 실행함(1걸음 이하는 모두)
         걸린 시간 2.4초

  ✘ 반례  행동 ship 안의 단언은 언제나 통과한다  test/proofs/current_memo_proof.rb:12
      이 반례는 탐색이 아니라 실제 실행에서 찾았습니다. 이 세계에서는 같은 상태에서 같은 걸음을 실행해도 결과가 한결같지 않아서(데이터베이스 밖, 프로세스 안에 남는 상태가 있는 것으로 보입니다) 탐색이 본 것을 믿을 수 없었습니다. 그래서 실제 실행을 짧은 것부터 하나씩, 각각 새 프로세스에서 빈 데이터베이스로 실행했습니다.
      빈 데이터베이스에서 처음부터 다시 실행해 재현했습니다:
        1. ship(actor: User#2, order: Order#1)
             브라우저  쿠키 _shop_session: (없음) → {"user_id"=>2}
        2. ship(actor: User#1, order: Order#1)  → 단언 실패
             (바뀐 것 없음)
      여기서 깨짐: Expected response to be a <403: forbidden>, but was a <422: Unprocessable Content>
        Response body: {"error":"cannot ship a pending order"}  (test/proofs/current_memo_proof.rb:15)

요약: 증명됨 0, 범위 안에서 증명됨 0, 반례 1, 모름 0
```

실제 실행은 실행 300개, 60초, 길이 4걸음(탐색의 가장 긴 경로가 더 길면 그만큼)까지 해 봅니다. 그 안에서 못 찾으면 "모름"이고,
몇 개를 몇 걸음까지 해 봤는지 알려 줍니다. 못 찾았다는 것은 아무것도 증명하지 않습니다.

## "모름"이 나오면

"모름"은 실패가 아니라 정직한 답입니다. 이유가 함께 나오고, 대개 고칠 수 있습니다.

| 보고서에 나오는 말 | 까닭 | 할 수 있는 일 |
| --- | --- | --- |
| 상태 N개 한도 / 시간 한도에 닿았습니다 | 세계가 끝나지 않거나 너무 큽니다 | `bound`를 적거나, 인자의 범위를 줄이거나, `budget`을 늘립니다 |
| 예외로 끝난 행동 | 행동이 예상하지 못한 예외를 냈습니다 | 일어나도 되는 예외면 블록 안에서 `rescue`, 아니면 그것이 버그입니다 |
| 같은 걸음을 다시 실행했더니 결과가 달랐습니다 | 무작위 값이나 프로세스에 남는 상태. 달랐던 곳이 함께 나옵니다 | 무작위 값을 정해진 값으로 바꾸거나, 남는 상태를 없앱니다 |
| 새 프로세스를 이 상태에서 시작했더니 … 달랐습니다 | 프로세스에 남는 상태(메모이제이션, 클래스 변수). 응답 코드만 달라도 잡습니다 | 남는 상태를 없앱니다. 실제로 깨지는 실행이 있으면 반례로 함께 나옵니다 |
| 세션 id·CSRF 토큰만 새로 뽑은 것으로 바꿔서 … 달랐습니다 | 앱이 `session.id`나 CSRF 토큰을 어딘가에 적어 두고 비교합니다 | 실제로 깨지는 실행이 있으면 반례로 함께 나옵니다. 없으면 그 세계는 Proven이 증명할 수 없습니다 |
| 앱이 다른 스레드에서 일을 했습니다 | 블록 안에서 `Thread.new` 등으로 스레드를 시작했습니다(위치가 함께 나옵니다) | 나중에 할 일은 `perform_later`로 큐에 넣습니다 |
| setup이 실행할 때마다 다른 상태를 만듭니다 | `SecureRandom`, `has_secure_token`, `has_secure_password`의 salt 등 | `setup`에서 그 값을 정해진 값으로 적습니다 |
| 데이터베이스에게 지금 시각을 물었습니다 | `CURRENT_TIMESTAMP`, `datetime('now')`. DB의 시계는 멈추지 않습니다 | `Time.current`를 SQL에 넘깁니다 |
| 시각 열로 정렬했는데 값이 같은 행이 여럿 | 멈춘 시계 때문에 생긴 같은 시각 | 행을 만드는 행동을 `travel 1.second`로 시작합니다 |
| 캐시에 값을 쓰거나 … 읽었습니다 | 캐시는 DB 밖의 상태입니다 | test 환경의 캐시를 `:null_store`로 둡니다 |
| 탐색하지 못한 작업이 있습니다 | 큐 어댑터가 test가 아닙니다 | test 환경에서는 `:test` 어댑터를 씁니다(Rails의 기본) |
| 확인 블록은 읽기만 해야 하는데 … | 확인 블록이 무언가를 바꿨습니다 | 바꾸는 일은 행동으로 옮깁니다 |
| 재현되지 않았습니다 | 탐색하던 프로세스에 쌓인 것 때문에만 나타난 일 | 앱에 숨은 상태가 있다는 신호입니다. 위 절을 보세요 |

## 실행하는 동안 일어나는 일

- Proven은 `RAILS_ENV=test`에서만 실행합니다. 다른 환경이면 앱을 부팅하기 전에 멈춥니다.
- 테스트 DB에 있던 행(픽스처 등)은 실행하는 동안 옆에 복사해 두었다가 끝나면 되돌립니다. 그동안 DB 파일 옆에 `*.proven-original`, `*.proven-lock`이 생겼다가 사라집니다.
  실행이 `kill -9`로 죽어 그 파일이 남았다면, 다음에 `proven`을 실행할 때 원래 내용으로 되돌리고 그렇게 했다고 알려 줍니다.
- 같은 테스트 DB로 `proven`을 둘 띄우거나 `proven`이 도는 동안 `bin/rails test`를 돌리지 마세요. 잠금 파일이 있으면 두 번째 `proven`은 실행을 거부합니다.
- 앱의 로거를 건드리지 않으므로 `log/test.log`가 실행한 만큼 자랍니다.
- 앱 코드를 실행하는 일(탐색, 재확인, 재현)은 전부 따로 fork한 프로세스가 합니다. 명령을 받은 프로세스는 앱을 부팅하고 DB를 지키기만 합니다.
- Ctrl-C나 SIGTERM으로 멈추면, 띄운 프로세스가 **모두 끝난 것을 확인한 뒤에** DB를 되돌립니다(최대 10초 기다립니다). 그 안에 확인하지 못하면
  되돌리기는 하되 실행 전 사본을 남기고 그렇게 알립니다. 다음 실행이 시작할 때 한 번 더 되돌립니다.

## 아직 못 하는 것

- SQLite 이외의 DB. 트리거, 가상 테이블, `WITHOUT ROWID` 표, 메모리 DB가 있으면 실행을 거부합니다. 실행 중에 스키마가 바뀌는 앱도 다루지 못합니다.
- 정수 전체나 문자열 전체처럼 끝없는 값의 범위. 적은 범위만 봅니다.
- 동시에 들어온 요청들의 경쟁 상태.
- 무작위 값이 DB에 들어가는 세계(`has_secure_token` 등). 지금은 "모름"입니다.
- 느립니다. 한 걸음에 2~9ms가 걸려, 실행 16,000번짜리 세계는 재확인까지 1분쯤 걸립니다. 상태마다 새 프로세스를 띄우는 재확인은 프로세스 하나에 0.2~0.6초가 들어,
  상태 20개쯤인 작은 증명도 10초쯤 걸립니다.
- 서버 쪽 세션 저장소(쿠키에는 id만 있는 경우)를 쓰는 앱의 로그인. 세션 id가 그대로 상태가 되어 세계가 끝나지 않습니다("모름").

결정과 실패한 시도, 알고 있는 한계는 [NOTES.md](NOTES.md)에 자세히 있습니다.

## 개발

```
bin/verify                    # Rails 8.0과 8.1에서 전부
bin/verify 8.1 planted        # 한 줄, 한 단계만
bin/verify 8.0 traps /캐시     # 이름으로 골라서
```

`verify/app`은 실제 Rails 8 앱입니다(계좌 이체, 주문·재고·포인트 적립 작업, 문서 접근 권한과 로그인, 출금과 감사 기록·알림 메일, 쿠폰, 순서대로 배송하기).
`bin/verify`는 이 앱으로 다음을 확인합니다.

| 단계 | 확인하는 것 |
| --- | --- |
| app | 앱이 진짜로 도는 앱인가(자체 테스트) |
| engine | 상태를 읽고 되돌리는 부분이 값, 저장 형식, 행 순서, id 카운터까지 정확한가 |
| baseline | 올바른 앱의 증명 7개에서 기대한 판정이 나오는가. 실행 뒤 앱 소스와 테스트 DB가 한 글자도 다르지 않은가 |
| planted | 일부러 심은 버그 22종을 반례로 잡는가. 그 반례가 **Proven 없이** 앱 코드만으로 재현되고, 버그가 없는 앱에서는 재현되지 않는가 |
| variants | 설정이 다른 앱(테스트를 실행기로 감싸지 않는 앱, 모든 코드를 미리 읽는 앱)에서도 같은가 |
| traps | 숨은 상태가 있는 앱 14가지에서 증명됐다고 하지 않는가. 실제로 새는 버그는 반례로 찾아내고, 그 반례가 Proven 없이도 재현되는가 |
| scenarios | 곤란한 증명 118가지(끝없는 세계, 무작위 값, 숨은 상태, 예외, 한도 초과, 읽기만 해야 하는 블록 …)에서 기대한 판정이 나오는가 |
| interrupts | Ctrl-C, SIGTERM, SIGHUP, 프로세스의 죽음 뒤에 테스트 DB가 원래대로 돌아오는가 |
| overlaps | 다른 실행과 겹칠 때 거절하고(같은 파일을 심볼릭 링크로 가리켜도), 거절당한 실행이 사본이나 잠금 파일을 남기지 않는가 |
