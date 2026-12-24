# 현장 시험: 남이 만든 실제 Rails 앱 두 개

Proven은 이 저장소의 샘플 앱(`verify/app`)으로만 검증해 왔다. 여기에는 **남이 만든 실제 앱**에 붙여 본 기록이 있다.

| 앱 | 고정한 커밋 | 무엇인가 | 라이선스 |
| --- | --- | --- | --- |
| [basecamp/once-campfire](https://github.com/basecamp/once-campfire) | `2581117b9a4e02200b33a02a711bdaecfa89e510` | 채팅 | MIT |
| [basecamp/fizzy](https://github.com/basecamp/fizzy) | `5652a9902d96a00c8803e5f7221550ef3b6646cd` | 칸반 보드 | O'Saasy |

두 앱 모두 Ruby 4.0.10, Rails 8.2.0.alpha(앱이 고정한 rails/rails 리비전), SQLite다. Proven의 하네스(`bin/verify`)는 Rails 8.0과 8.1에서만 돌므로, 이 조합에서
Proven은 실행마다 "지금의 Rails 8.2.0.alpha에서는 검증한 적이 없습니다"라고 적는다. 그 조합에서의 근거는 이 시험 자체다.

**앱의 코드는 이 저장소에 없다.** `setup.sh`가 고정한 커밋을 받아 온다. 여기 있는 것은 우리가 적은 것뿐이다: 증명, 일부러 심은 버그(패치), Proven 없이
재현하는 스크립트, 보고서. 앱은 한 글자도 고치지 않는다(심은 버그는 실행하는 동안만 넣었다가 되돌린다).

## 시험의 규칙

시험은 서로 독립된 두 서브 에이전트가 한 앱씩 맡아서 했다. 받은 규칙은 이렇다.

- 그 앱에서 정말 중요한 불변식을 **코드를 읽고 스스로 골라** 증명으로 적고, 성질마다 판정을 받는다.
- 일부러 버그를 심어 반례로 잡고, 그 반례를 **Proven 없이 앱 코드만으로** 재현한다. 버그가 없는 앱에서는 재현되지 않아야 한다.
- Proven이 다루지 못한 것은 무엇이 왜 막혔는지 적는다. **통과시키려고 Proven의 거부나 "모름"을 느슨하게 만들지 않는다.** 증명을 헛되이 참이 되게
  좁히지도 않는다.
- Proven의 판정이 틀렸다고 보이면(거짓 증명, 실제 앱에서 일어나지 않는 반례, 사실이 아닌 문장) 그것이 가장 중요한 발견이다: 가장 작은 증명으로 줄여 보고한다.

에이전트가 쓴 보고는 `campfire/REPORT.md`, `fizzy/REPORT.md`에 그대로 있다(그때의 엔진은 커밋 전의 스냅숏이었고, 보고서에 어느 것인지 적혀 있다).
시험이 드러낸 엔진의 결함과 고친 것은 [NOTES.md](../NOTES.md)의 D129~D138, F43~F45와 "현장 시험" 절에 있다.

## 다시 돌리는 법

```
field/setup.sh campfire        # 고정한 커밋을 field/campfire/app 에 받아 오고, 번들과 테스트 DB를 준비한다
cd field/campfire
./prove.sh proofs/second/open_rooms_proof.rb                     # Proven 한 번 (종료 코드 0 증명됨, 1 반례, 2 모름, 3 실행 못 함)
./with_bug.sh bugs/05-join-a-doomed-room.patch ./prove.sh proofs/second/open_rooms_proof.rb
./run.sh ../reenact/truth.rb                                     # Proven 없이: 앱 자신의 Gemfile로 스크립트 하나
./trial.sh                                                       # 전부: 증명, 심은 버그, 반례마다 Proven 없는 재현
```

- 앱이 요구하는 Ruby(4.0.10)가 PATH에 없으면 `FIELD_RUBY_BIN=/path/to/ruby-4.0.10/bin`을 준다.
- `Gemfile.proven`은 앱의 `Gemfile`을 그대로 읽고 이 저장소의 gem을 더한다. 앱의 `Gemfile`과 `Gemfile.lock`은 건드리지 않는다.
- 같은 사본에서 두 가지를 함께 돌리지 않는다(테스트 DB가 하나다). 나란히 돌리려면 `cp -r app app2` 뒤에 `APP=app2`를 준다.
