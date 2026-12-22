# Property

Rails 앱 자체를 모델로 삼는 탐색기입니다. 아직 스파이크 단계입니다.

## 풀려는 문제

에이전트가 쓴 변경을 에이전트가 쓴 테스트로 검증하면, 둘이 같은 방향으로 틀렸을 때 아무도 모릅니다. 테스트는 예시이고, 예시는 쓴 쪽의 이해만큼만 맞습니다. 사람이 diff를 읽지 않고 변경을 맡기려면 에이전트가 쓰지 않은 판정 기준이 앱 전체 동작을 덮어야 합니다.

Property는 예시를 쓰는 대신 탐색합니다.

| | |
|---|---|
| 상태 | 데이터베이스 |
| 행동 | 앱이 실제로 렌더한 폼을, fixtures의 각 사용자로 제출하는 것 |
| 판정 | 내장 속성과, 사람이 쓴 불변식 몇 줄 |
| 반례 | 가장 짧은 행동 순서를 그대로 실행되는 통합 테스트로 출력 |

## 동작

1. fixtures 상태에서 시작해 각 사용자로 링크를 따라가며 페이지와 폼을 모읍니다.
2. 폼마다 기본 제출 한 번과, 필드 하나씩만 경계값으로 바꾼 제출을 만듭니다. 숫자 필드는 0, -1, 정수 상한을 넣고, 텍스트 필드는 같은 이름의 컬럼에 실제로 들어 있는 값을 넣습니다.
3. 한 사용자가 본 폼과 페이지를 다른 사용자로도 시도합니다. 지나온 화면에 남아 있던 폼도 다시 제출합니다.
4. 행동마다 세이브포인트를 열고, 판정한 뒤 되돌립니다. 그래서 실제 앱 위에서 행동 순서를 깊이 제한까지 체계적으로 나열할 수 있습니다. 같은 DB 상태는 한 번만 펼칩니다.
5. 위반이 나오면 가장 짧은 순서를 `test/counterexamples/`에 테스트 파일로 씁니다.

내장 속성은 설정 없이 동작합니다.

- **500**: 앱이 처리하지 못한 예외로 끝나는 요청이 없다.
- **읽기 격리, 쓰기 격리**: 앱이 그 사용자에게 보여 준 적 없는 행동으로 남의 페이지를 열거나 남의 행을 바꿀 수 없다. 소유자는 `belongs_to`를 따라 사용자 모델까지 가는 가장 짧은 길로 추론합니다.
- **유효성**: 요청이 바꾼 레코드는 여전히 `valid?`이다.
- **GET 안전성**: 페이지를 여는 것만으로 데이터가 바뀌지 않는다.

불변식은 사람이 소유하는 파일 하나에 적습니다.

```ruby
# test/properties.rb
Property.configure do |property|
  property.actors { User.order(:name) }
  property.label(&:name)
  property.sign_in { |session, user| session.post "/session", params: { user_id: user.id } }

  property.always("주문 합계는 음수가 아니다") { Order.where("total_cents < 0").none? }
  property.always("재고는 음수가 아니다") { Product.where("stock < 0").none? }
end
```

탐색은 통합 테스트 하나입니다.

```ruby
# test/property_test.rb
class PropertyTest < ActionDispatch::IntegrationTest
  test "어떤 행동 순서로도 속성이 깨지지 않는다" do
    report = Property.explore(depth: 2)
    puts report
    assert report.ok?
  end
end
```

반례는 이런 파일로 나옵니다. 앱을 고치면 통과합니다.

```ruby
class Counterexample07Test < ActionDispatch::IntegrationTest
  include Property::TestHelper

  test "[불변식] 결제된 주문에는 결제가 정확히 하나 있다" do
    act "alice", :post, "/orders/446630203/pay"
    assert_holds { act "alice", :post, "/orders/446630203/pay" }
  end
end
```

## 실행해 보기

`demo/shop`은 버그 여섯 개를 심어 둔 작은 쇼핑 앱입니다. 심은 자리는 코드에 주석으로 표시해 두었습니다.

```sh
cd demo/shop
bundle install
bin/rails db:prepare

bin/rails test test/property_test.rb      # 위반 8건을 찾고 반례 테스트 8개를 씁니다
bin/rails test test/counterexamples       # 8개 모두 실패합니다

git apply fixes.patch                     # 버그를 고칩니다
bin/rails test test/counterexamples       # 8개 모두 통과합니다
bin/rails test test/property_test.rb      # 위반 없음
DEPTH=3 bin/rails test test/property_test.rb
```

## 스파이크 결과

Rails 8.1.4.1, SQLite, 테이블 6개, 사용자 2명 기준입니다.

| 앱 상태 | 깊이 | 상태 | 행동 | 페이지 열람 | 시간 | 위반 |
|---|---|---|---|---|---|---|
| 버그 6개가 있는 앱 | 2 | 239 | 602 | 1,824 | 약 28초 | 8건 |
| 고친 앱 | 2 | 128 | 458 | 982 | 약 17초 | 0건 |
| 고친 앱 | 3 | 1,186 | 5,020 | 9,974 | 약 160초 | 0건 |

- 심어 둔 버그 여섯 개를 모두 찾았습니다. 셋은 내장 속성이, 셋은 불변식이 잡았습니다.
- 버그 여섯 개를 고친 뒤 심지 않은 버그 두 개를 더 찾았습니다.
  - 결제한 뒤에도 예전 화면에 남아 있던 쿠폰 폼이 먹혀서 주문 합계가 결제 금액과 달라집니다.
  - 수정 패치의 재고 검사가 줄 단위여서, 같은 상품을 두 줄로 담으면 재고가 음수가 됩니다. 깊이 3에서만 나옵니다.
- `fixes.patch`는 이 여덟 개를 모두 고친 상태입니다.

## 아직 안 되는 것

- 데모 앱 하나에서만 돌려 봤습니다. 실제 앱에서의 적중률과 오탐률은 모릅니다.
- SQLite만 확인했습니다. PostgreSQL은 세이브포인트로 되돌려도 시퀀스가 돌아가지 않아서, id를 정규화해야 반례가 재현됩니다.
- HTML 폼만 행동으로 봅니다. JSON API, 체크박스와 라디오 버튼, 파일 업로드, GET 폼, JavaScript는 다루지 않습니다.
- DB 밖의 상태는 쿠키만 되돌립니다. 캐시, 메일함, Job 큐, 클래스 수준 메모이제이션은 가지 사이에 샙니다.
- Job 실행과 시간 경과는 아직 행동이 아닙니다.
- 깊이가 하나 늘 때마다 비용이 약 열 배 늡니다. 실제 앱에는 우선순위를 두는 탐색과 병렬 실행이 필요합니다.

## 다음

- 실제 오픈소스 Rails 앱에서 격리와 500 판정의 적중률 확인
- 앱 안의 AI 에이전트가 쓰는 도구를 행동으로 추가. 모델이 고를 수 있는 도구 호출을 전부 나열하면, 모델이 무엇을 출력하든 불변식이 지켜지는지 LLM 없이 확인할 수 있습니다.
- Job 실행과 재시도, 시간 경과를 행동으로 추가
- 같은 행동 순서를 기준 커밋과 현재 커밋에서 실행해 비교
