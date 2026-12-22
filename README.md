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
         시계: 2026-12-22 17:50:07 UTC에 멈춰 있음
  탐색   상태 400개, 실행 16,000번, 가장 긴 경로 3걸음. 더 갈 곳이 없을 때까지 모두 실행함
         범위 "이체 기록은 3건까지" 밖으로 나가는 실행 2,401번은 따라가지 않음 → 범위 밖에서는 아무것도 확인하지 않았습니다
         재확인: 모든 실행을 다른 순서로 다시 → 16,000번 모두 처음과 같은 결과
         걸린 시간 66.6초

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
어느 계좌에서 어느 계좌로, 얼마를, 어떤 순서로 보내든. 위 출력은 이 저장소의 실제 Rails 8 앱(`verify/app`)에서 나온 그대로입니다.

- Rails 8.0 이상, Ruby 3.2 이상. 지금은 SQLite만 지원합니다.
- 변경할 때마다 실제 Rails 8.0 / 8.1 앱으로 검증합니다(`bin/verify`, 아래 "개발" 참고).

## 정직함에 대한 약속

Proven이 절대 하지 않는 일:

- **증명하지 못한 것을 증명했다고 말하지 않습니다.** 끝까지 보지 못했거나, 같은 실행이 다른 결과를 냈거나, Proven이 다루지 못하는 것이 섞여 있으면 답은 "모름"입니다.
- **재현되지 않는 것을 반례라고 하지 않습니다.** 모든 반례는 빈 데이터베이스에서 처음부터 다시 실행해 확인한 것입니다.
- **앱의 동작을 바꾸지 않습니다.** 앱의 코드를 고치거나 덮어쓰지 않고, test 환경에서만 실행하며, 테스트 DB는 끝나면 원래 내용 그대로 되돌립니다.

## 설치

```ruby
# Gemfile
group :development, :test do
  gem "proven"
end
```

증명은 `test/proofs/**/*_proof.rb`(또는 `spec/proofs/`, `proofs/`)에 둡니다.

```
bundle exec proven                         # 모든 증명
bundle exec proven test/proofs/order_proof.rb
bundle exec proven --only Transfer         # 이름에 Transfer가 들어간 증명만
```

## 증명 쓰기

증명은 작은 **세계** 를 적는 일입니다: 어떻게 시작하고(`setup`), 무슨 일이 일어날 수 있고(`action`), 무엇이 언제나 참이어야 하는가(`always`).

### `setup` — 세계의 시작

빈 데이터베이스에서 실행됩니다. 테스트의 `setup`과 같습니다(픽스처는 불러오지 않습니다).
여기서 만든 인스턴스 변수는 다른 블록에서 쓸 수 있습니다.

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

인자의 값은 이렇게 적습니다.

| 적는 것 | 뜻 |
| --- | --- |
| `Account` | 그 순간 DB에 있는 모든 계좌 |
| `Order.where(status: "paid")` | 그 순간 조건에 맞는 주문 |
| `0..3`, `[true, false]`, `%w[a b]` | 적힌 값 전부 |
| `->(product:) { 1..product.stock }` | 그 순간 계산한 값(앞선 인자를 받을 수 있음) |

일어나도 되는 예외는 블록 안에서 `rescue` 하세요. **예상하지 못한 예외로 끝나는 행동은 "문제"로 보고되고, 그 증명의 판정은 "모름"이 됩니다.**
(오타 하나로 모든 행동이 `NoMethodError`를 내면 세계가 움직이지 않아 무엇이든 참이 되기 때문입니다.)

행동 안에서는 테스트처럼 요청을 보내고 단언할 수 있습니다. 행동 안의 단언은 그 자체로 "언제나 통과해야 하는 성질"입니다.

```ruby
action :read, reader: User, document: Document do |reader:, document:|
  post session_path, params: { name: reader.name }
  get document_path(document)
  if reader.admin? || reader == document.owner || !document.confidential?
    assert_response :ok
  else
    assert_response :not_found
  end
end
```

### `always` — 언제나 참이어야 하는 것

닿을 수 있는 모든 상태에서 블록이 참이어야 합니다. 블록은 읽기만 할 수 있습니다(DB에 쓰려 하면 막고 "모름"으로 답합니다).

```ruby
always "재고는 음수가 되지 않는다" do
  Product.where("stock < 0").none?
end
```

### `sometimes` — 일어날 수 있어야 하는 것

적어도 한 상태에서 참이어야 합니다. 세계가 너무 좁아서 `always`가 공허하게 참이 되는 일을 막아 줍니다.

```ruby
sometimes "주문이 배송까지 간다" do
  Order.shipped.exists?
end
```

### `bound` — 세계의 한계

행이 끝없이 쌓이는 표가 있으면 세계에 끝이 없습니다. `bound`로 살펴볼 범위를 정합니다. 블록이 거짓인 상태는 탐색하지도 확인하지도 않습니다.

```ruby
bound "이체 기록은 3건까지" do
  Transfer.count <= 3
end
```

`bound`에 잘린 경우가 하나라도 있으면 판정은 "증명됨"이 아니라 **"범위 안에서 증명됨"** 입니다.

### 그 밖에

```ruby
budget states: 50_000, seconds: 600   # 이만큼 보고도 끝나지 않으면 멈추고 "모름" (기본 20,000개 / 300초)
clock Time.utc(2030, 1, 1)            # 시계가 멈춰 있을 시각 (기본: 실행을 시작한 시각)
```

행동 안에서 `travel 1.day`, `travel_to time`으로 시계를 움직일 수 있습니다.

## 판정 읽기

| 판정 | 뜻 | 종료 코드 |
| --- | --- | --- |
| ✔ **증명됨** | 적은 세계에서 닿을 수 있는 모든 상태를 실제로 만들어 확인했고, 전부 참이었습니다. | 0 |
| ✔ **범위 안에서 증명됨** | `bound` 안에서는 위와 같습니다. 범위 밖은 아무것도 확인하지 않았습니다. | 0 |
| ✘ **반례** | 깨지는 사례를 찾았고, 빈 DB에서 처음부터 다시 실행해 재현했습니다. | 1 |
| ? **모름** | 위 어느 것도 확정하지 못했습니다. 이유를 함께 적습니다. | 2 |

`sometimes`는 실제로 일어나는 경로를 재현하면 "증명됨", 끝까지 본 세계 어디에서도 일어나지 않으면 "거짓"(종료 코드 1)입니다.
실행 자체를 못 했으면 종료 코드는 3입니다. 여러 판정이 섞이면 반례(1)가 모름(2)보다, 모름이 증명(0)보다 앞섭니다.

판정에는 언제나 **무엇에 대한 말인지** 가 함께 찍힙니다(위 출력의 "세계"와 "탐색").
위 예에서 두 `always`가 "증명됨"이 아니라 "범위 안에서 증명됨"인 것은, 이체 기록이 3건을 넘는 경우는 보지 않았기 때문입니다.

버그가 있으면 이렇게 나옵니다(`TransferFunds`에서 자기 자신에게 이체하는 것을 막는 줄을 지웠을 때).

```
TransferProof  test/proofs/transfer_proof.rb
  세계   시작: accounts 2행, users 2행
         행동: transfer(from: 모든 Account, to: 모든 Account, amount: -1..8)
         범위: "이체 기록은 3건까지"인 상태만
         시계: 2026-12-22 17:49:44 UTC에 멈춰 있음
  탐색   상태 2개, 실행 3번, 가장 긴 경로 1걸음. 중간에 멈춤(반례가 나와서 탐색을 멈췄습니다(끝까지 보려면 --keep-going))
         걸린 시간 0.2초

  ? 모름  잔액은 음수가 되지 않는다  test/proofs/transfer_proof.rb:21
      반례가 나와서 탐색을 멈췄습니다(끝까지 보려면 --keep-going). 이 성질은 길이 0 이하의 모든 실행에서 깨지지 않았지만, 그보다 긴 실행은 확인하지 못했습니다.
  ✘ 반례  돈은 생기지도 사라지지도 않는다  test/proofs/transfer_proof.rb:25
      빈 데이터베이스에서 처음부터 다시 실행해 재현했습니다:
        1. transfer(from: Account#1, to: Account#1, amount: 1)
             accounts#1  balance: 5 → 6
             + transfers#1  source_id: 1, destination_id: 1, amount: 1
      여기서 깨짐: 블록이 false을(를) 돌려주었습니다
  ✔ 증명됨  (일어날 수 있다) 이체가 실제로 일어난다  test/proofs/transfer_proof.rb:29
      빈 데이터베이스에서 처음부터 다시 실행해 재현했습니다:
        1. transfer(from: Account#1, to: Account#1, amount: 1)
             accounts#1  balance: 5 → 6
             + transfers#1  source_id: 1, destination_id: 1, amount: 1
      이 상태에서 참이 됩니다.

요약: 증명됨 1, 범위 안에서 증명됨 0, 반례 1, 모름 1
```

각 걸음 아래에는 그 걸음이 DB에서 바꾼 행이 그대로 나옵니다. 걸음을 그대로 따라 하면 여러분의 앱에서 같은 일이 일어납니다.
`--json FILE`로 같은 내용을 기계가 읽을 수 있는 형태로 받을 수 있습니다.

## "증명됨"의 정확한 뜻

Proven은 수식으로 추론하지 않습니다. **세계의 모든 경우를 실제 앱 코드로 실행합니다.**

1. 빈 DB에서 `setup`을 실행한 것이 시작 상태입니다.
2. 그 상태에서 모든 행동을 모든 인자 조합으로 실행합니다. 처음 보는 상태가 나오면 거기서도 똑같이 합니다.
3. 더 이상 새 상태가 나오지 않으면 세계의 모든 상태를 본 것입니다. 그 모든 상태에서 `always`를 확인했습니다.
4. 마지막으로 모든 실행을 다른 순서로 한 번 더 해서, 같은 상태에서 같은 행동이 언제나 같은 결과를 내는지 확인합니다.
   한 번이라도 다르면(무작위 값, DB 밖에 숨은 상태) 판정은 "모름"입니다.

상태란 **DB의 모든 표의 모든 행 + 다음에 발급될 id + 시계** 입니다. 두 상태가 같다는 것은 이것이 전부 같다는 뜻입니다.

그래서 "증명됨"은 다음에 대한 말입니다.

- **적은 세계에 대해서만.** `amount: -1..8`로 증명한 것은 그 값들에 대한 증명입니다. 9는 보지 않았습니다. 세계에 없는 행동(관리자의 수동 수정, 다른 경로의 코드)도 보지 않았습니다.
- **한 번에 한 가지 일만 일어나는 세계.** 두 요청이 동시에 들어와 서로 끼어드는 경우(경쟁 상태)는 보지 않습니다.
- **멈춘 시계.** 시간은 행동이 `travel`로 움직일 때만 흐릅니다.
- **DB에 보이는 것.** 캐시, 파일, 외부 서비스처럼 DB 밖에 있는 상태는 상태로 치지 않습니다. 그런 것이 결과를 바꾸면 4번에서 드러나 "모름"이 되지만,
  아주 드물게만 달라지는 코드는 놓칠 수 있습니다.
- **test 환경의 앱.** 운영 환경에서만 다른 설정은 보지 않습니다.

## 아직 못 하는 것

- 큐에 들어간 작업(Active Job)이 나중에 하는 일은 탐색하지 않습니다. 행동이 작업을 큐에 넣으면 그 증명은 "모름"입니다.
- SQLite 이외의 DB, 트리거, 가상 테이블, `WITHOUT ROWID` 표가 있으면 실행을 거부합니다.
- 정수 전체나 문자열 전체처럼 끝없는 값의 범위는 다루지 못합니다. 적은 범위만 봅니다.
- 느립니다. 한 번의 실행에 2~4ms가 걸려, 실행 16,000번짜리 세계는 1분쯤 걸립니다.

자세한 결정과 실패한 시도는 [NOTES.md](NOTES.md)에 있습니다.

## 개발

```
bin/verify              # Rails 8.0과 8.1에서 전부
bin/verify 8.1 planted  # 한 줄, 한 단계만
```

`verify/app`은 실제 Rails 8 앱입니다(계좌 이체, 주문과 재고, 문서 접근 권한). `bin/verify`는 이 앱으로 다음을 확인합니다.

- 올바른 앱에서 기대한 판정이 나오고, 실행 뒤 앱 소스와 테스트 DB가 한 글자도 달라지지 않는다.
- 일부러 심은 버그 10종을 모두 반례로 잡고, 그 반례가 **Proven 없이** 앱 코드만으로 재현되며, 버그가 없는 앱에서는 재현되지 않는다.
- "증명됨"이 나오면 안 되는 15가지 상황(끝없는 세계, 무작위 값, 숨은 상태, 예외, 한도 초과, 큐 작업 …)에서 "모름"이라고 답한다.
- 상태를 읽고 되돌리는 부분이 값, 저장 형식, 행 순서, id 카운터까지 정확하다.
