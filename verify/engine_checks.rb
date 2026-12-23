# frozen_string_literal: true

# 상태를 읽고 되돌리는 부분(Proven::Store::Sqlite, Proven::Database)이 정확한지 확인한다.
# 앱의 DB가 아니라, 까다로운 값들을 넣은 임시 SQLite 파일을 쓴다.
#
#   bin/rails runner -e test ../engine_checks.rb

require "tmpdir"
require "sqlite3"

checks = 0
check = lambda do |name, ok|
  abort "  FAILED #{name}" unless ok
  checks += 1
  puts "  ok #{name}"
end

def scratch(directory, name, statements)
  path = File.join(directory, "#{name}.sqlite3")
  database = SQLite3::Database.new(path)
  database.execute("PRAGMA journal_mode = WAL")
  statements.each { |statement| database.execute(statement) }
  config = ActiveRecord::DatabaseConfigurations::HashConfig.new("test", name, { adapter: "sqlite3", database: path })
  [database, config]
end

def dump(database)
  tables = database.execute("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name").flatten
  tables.to_h do |table|
    rows = database.execute(%(SELECT rowid, typeof(rowid), * FROM "#{table}" ORDER BY rowid))
    types = database.execute(%(SELECT * FROM pragma_table_info('#{table}'))).map { |column| column[1] }
    typed = types.map { |column| database.execute(%(SELECT typeof("#{column}") FROM "#{table}" ORDER BY rowid)).flatten }
    [table, [rows, typed]]
  end
end

Dir.mktmpdir("proven-engine") do |directory|
  app, config = scratch(directory, "tricky", [
    %(CREATE TABLE "things" ("id" INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, "name" varchar, "price" decimal, "ratio" float, "payload" blob, "flag" boolean, "note" text, "doubled" integer GENERATED ALWAYS AS ("id" * 2) VIRTUAL)),
    %(CREATE TABLE "joins" ("left_id" integer, "right_id" integer)),
    %(CREATE TABLE "keyed" ("code" varchar PRIMARY KEY, "value" integer)),
    %(CREATE TABLE "children" ("id" INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, "thing_id" integer NOT NULL REFERENCES "things" ("id") ON DELETE CASCADE)),
    %(CREATE TABLE "schema_migrations" ("version" varchar PRIMARY KEY)),
    %(INSERT INTO "schema_migrations" VALUES ('1'))
  ])
  app.execute("PRAGMA foreign_keys = ON")
  store = Proven::Store::Sqlite.new(config, internal_tables: ["schema_migrations"])
  database = Proven::Database.new([store])

  empty = database.snapshot
  check.call "빈 DB를 읽는다", empty == database.empty

  binary = "\x00\xFF\x10binary".b
  app.execute(%(INSERT INTO "things" ("name", "price", "ratio", "payload", "flag", "note") VALUES (?, ?, ?, ?, ?, ?)), ["가나다 'quoted' \"double\"", 12.5, 0.1 + 0.2, SQLite3::Blob.new(binary), 1, nil])
  app.execute(%(INSERT INTO "things" ("name", "price", "ratio", "payload", "flag", "note") VALUES (?, ?, ?, ?, ?, ?)), ["", 9_007_199_254_740_993, -0.0, nil, 0, "line\nbreak"])
  app.execute(%(INSERT INTO "things" ("name") VALUES ('gone')))
  app.execute(%(DELETE FROM "things" WHERE "name" = 'gone')) # id 3은 버려지고, 다음 id는 4가 되어야 한다
  app.execute(%(INSERT INTO "joins" VALUES (2, 1)))
  app.execute(%(INSERT INTO "joins" VALUES (1, 1)))
  app.execute(%(DELETE FROM "joins" WHERE "left_id" = 2))
  app.execute(%(INSERT INTO "joins" VALUES (0, 9))) # 물리적 순서: (1,1) 다음에 (0,9)
  app.execute(%(INSERT INTO "keyed" VALUES ('b', 2)))
  app.execute(%(INSERT INTO "keyed" VALUES ('a', 1)))
  app.execute(%(INSERT INTO "children" ("thing_id") VALUES (1)))

  full = database.snapshot
  before = dump(app)
  check.call "앱이 쓴 뒤에는 달라졌음을 안다", full != empty
  check.call "앱이 쓰지 않았으면 다시 읽지 않고 같은 것을 돌려준다", database.snapshot.equal?(full)

  database.restore(empty)
  check.call "비운 뒤에는 모든 테이블이 비어 있다", %w[things joins keyed children].all? { |table| app.execute(%(SELECT COUNT(*) FROM "#{table}")) == [[0]] }
  check.call "내부 테이블(schema_migrations)은 건드리지 않는다", app.execute(%(SELECT COUNT(*) FROM "schema_migrations")) == [[1]]

  database.restore(full)
  check.call "되돌리면 값과 저장 형식(정수/실수/문자/BLOB/NULL)이 그대로다", dump(app) == before
  check.call "되돌리면 행의 물리적 순서(rowid)도 그대로다", app.execute(%(SELECT * FROM "joins")) == [[1, 1], [0, 9]]
  check.call "BLOB은 BLOB으로 돌아온다", app.execute(%(SELECT typeof("payload"), "payload" FROM "things" WHERE "id" = 1)) == [["blob", binary]]
  check.call "2^53보다 큰 정수도 정확하다", app.execute(%(SELECT "price" FROM "things" WHERE "id" = 2)) == [[9_007_199_254_740_993]]

  app.execute(%(INSERT INTO "things" ("name") VALUES ('next')))
  check.call "되돌린 뒤 새 행의 id는 원래 이어질 번호(4)다", app.execute(%(SELECT "id" FROM "things" WHERE "name" = 'next')) == [[4]]
  check.call "생성 열(GENERATED)은 SQLite가 다시 계산한다", app.execute(%(SELECT "doubled" FROM "things" WHERE "name" = 'next')) == [[8]]

  later = database.snapshot
  changes = database.changes(full, later)
  check.call "바뀐 행을 찾아낸다", changes.map { |change| [change.table, change.kind, change.id] } == [["things", :insert, 4]]

  database.restore(full)
  app.execute(%(DELETE FROM "things" WHERE "id" = 1)) # 앱 쪽 연결에서는 외래 키가 켜져 있어 children도 지워진다
  check.call "앱 연결의 외래 키 동작(CASCADE)은 그대로다", app.execute(%(SELECT COUNT(*) FROM "children")) == [[0]]
  database.restore(full)
  check.call "CASCADE로 지워진 행도 되돌린다", dump(app) == before
  check.call "앱 연결의 외래 키 설정을 바꾸지 않았다", app.execute("PRAGMA foreign_keys") == [[1]]

  # 프로세스를 나누기(fork) 전에는 엔진의 연결을 닫는다. 다시 열어도 읽는 내용은 같아야 한다.
  database.restore(full)
  database.suspend
  check.call "연결을 닫았다가 다시 열어도 같은 내용을 읽는다", database.snapshot == full
  database.suspend
  database.restore(empty)
  database.restore(full)
  check.call "연결을 닫았다가 다시 연 뒤에도 정확히 되돌린다", dump(app) == before

  store.close
  app.close

  # 시각: 두 상태를 구별할 때, 시계가 내준 시각은 "몇 초인가"와 "다른 시각들과의 앞뒤"로만 센다(Timeline).
  # 시계가 내준 적 없는 값(누군가 적어 넣은 값)은 소수점 아래까지 그 값 그대로 센다.
  timed, timed_config = scratch(directory, "timed", [
    %(CREATE TABLE "events" ("id" INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, "name" varchar, "created_at" datetime(6) NOT NULL, "seen_at" datetime(6), "day" date)),
    %(CREATE TABLE "coarse" ("id" INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, "at" datetime(0), "fine" datetime(6)))
  ])
  timed_store = Proven::Store::Sqlite.new(timed_config, internal_tables: [])
  timed_database = Proven::Database.new([timed_store])
  timeline = Proven::Timeline
  from_the_clock = ->(_fraction) { true }
  written_by_hand = ->(_fraction) { false }
  identity = lambda do |own = from_the_clock|
    snapshot = timed_database.snapshot
    marks = timeline.marks(timeline.ranks(snapshot.profiles), &own)
    snapshot.profiles.map { |profile| timeline.key(profile, marks) }
  end
  timed.execute(%(INSERT INTO "events" ("name", "created_at", "seen_at", "day") VALUES ('a', '2027-01-01 00:00:00.000003', NULL, '2027-01-01')))
  timed.execute(%(INSERT INTO "events" ("name", "created_at", "seen_at", "day") VALUES ('b', '2027-01-01 00:00:00.000009', '2027-01-01 00:00:00.000009', '2027-01-01')))
  first = identity.call
  exact_first = timed_database.snapshot
  set = lambda do |a, b, seen = b|
    timed.execute(%(UPDATE "events" SET "created_at" = '#{a}' WHERE "name" = 'a'))
    timed.execute(%(UPDATE "events" SET "created_at" = '#{b}', "seen_at" = '#{seen}' WHERE "name" = 'b'))
    identity.call
  end
  check.call "순서가 같으면 마이크로초가 달라도 같은 상태다",
    set.call("2027-01-01 00:00:00.000040", "2027-01-01 00:00:00.000041") == first
  check.call "그래도 저장해 둔 내용은 마이크로초까지 그대로다", timed_database.snapshot != exact_first
  check.call "순서가 바뀌면 다른 상태다", set.call("2027-01-01 00:00:00.000041", "2027-01-01 00:00:00.000040") != first
  check.call "같은 시각이던 둘이 달라지면 다른 상태다",
    set.call("2027-01-01 00:00:00.000040", "2027-01-01 00:00:00.000041", "2027-01-01 00:00:00.000042") != first
  check.call "두 시각이 같아지면 다른 상태다", set.call("2027-01-01 00:00:00.000005", "2027-01-01 00:00:00.000005") != first
  check.call "초가 다르면 다른 상태다", set.call("2027-01-01 00:00:00.000003", "2027-01-01 00:00:01.000009") != first
  check.call "초에 딱 떨어지는 시각은 어떤 소수점 아래 시각과도 다르다",
    set.call("2027-01-01 00:00:00", "2027-01-01 00:00:00.000009") != first
  set.call("2027-01-01 00:00:00.000003", "2027-01-01 00:00:00.000009")
  by_hand = identity.call(written_by_hand)
  set.call("2027-01-01 00:00:00.000003", "2027-01-01 00:00:00.000010")
  check.call "시계가 내준 적 없는 소수점 아래 값은, 순서가 같아도 그 값 그대로 구별한다", identity.call(written_by_hand) != by_hand
  check.call "시계가 내준 값이면 같은 두 상태가 같다", identity.call == first
  mixed = ->(hand) { identity.call(->(fraction) { fraction != hand }) }
  one_by_hand = mixed.call(10)
  set.call("2027-01-01 00:00:00.000004", "2027-01-01 00:00:00.000010")
  check.call "시계가 내준 값과 적어 넣은 값이 섞여 있으면, 시계가 내준 쪽만 순서로 센다", mixed.call(10) == one_by_hand
  set.call("2027-01-01 00:00:00.000004", "2027-01-01 00:00:00.000011")
  check.call "섞여 있을 때 적어 넣은 값이 달라지면 다른 상태다", mixed.call(11) != one_by_hand
  check.call "마이크로초보다 잘게 적힌 시각은 손대지 않는다",
    timeline.split("2027-01-01T00:00:00.000000123Z").nil? && timeline.split("2027-01-01 00:00:00.000012") == ["2027-01-01 00:00:00", 12, "", 6]
  check.call "같은 순간을 자릿수가 다르게 적은 두 글자는 서로 다른 값이다",
    timeline.of("2027-01-01 10:00:00.5").skeleton != timeline.of("2027-01-01 10:00:00.50").skeleton
  check.call "작업과 변수 안의 시각도 같은 방법으로 센다",
    timeline.of({ "enqueued_at" => "2027-01-01T00:00:00.000007000Z", "at" => [{ "time" => 1_800_000_000_000_012_000, "zone" => "UTC" }] }).fractions == [7, 12]
  timed.execute(%(INSERT INTO "coarse" ("at", "fine") VALUES ('2027-01-01 00:00:00', '2027-01-01 00:00:00.000001')))
  timed.execute(%(INSERT INTO "coarse" ("at", "fine") VALUES (NULL, '2027-01-01 00:00:00.000002')))
  timed.execute(%(INSERT INTO "coarse" ("at", "fine") VALUES (NULL, '2027-01-01 00:00:00.000002')))
  ties = -> { timed_database.snapshot.images.first.profiles.transform_values(&:tie).compact }
  check.call "초 단위로 선언된 열: NULL끼리, 그리고 마이크로초 열의 같은 값은 문제 삼지 않는다", ties.call.empty?
  timed.execute(%(INSERT INTO "coarse" ("at", "fine") VALUES ('2027-01-01 00:00:00', '2027-01-01 00:00:00.000004')))
  check.call "초 단위로 선언된 열에 같은 시각이 둘 생기면 알아챈다", ties.call == { "coarse" => ["at", "2027-01-01 00:00:00"] }
  timed_store.close
  timed.close

  # 값 구별: 상태의 일부가 되는 Ruby 값(큐 작업, 증명의 변수, 쿠키의 뜻)을 구별하는 방법.
  exact = Proven::Values.method(:exact)
  different = [
    [1, 1.0], [0.0, -0.0], ["abc", "abc".b], ["a", :a], [nil, false], [nil, ""], [[], {}], [[1, [2]], [[1], 2]],
    [{ "a" => 1 }, { "a" => 1.0 }], [{ "a" => 1, "b" => 2 }, { "b" => 2, "a" => 1 }], [["ab", "c"], ["a", "bc"]],
    [2**70, (2**70).to_f], ["1", 1], [[nil], []], [{ "a" => [] }, { "a" => {} }]
  ]
  check.call "형식이나 내용이 다른 값은 다르다고 한다(1과 1.0, 0.0과 -0.0, 글자와 BLOB …)",
    different.all? { |one, other| exact.call(one) != exact.call(other) }
  word = "args".freeze
  shared = { word => [1], "names" => [word, word] }
  copied = Marshal.load(Marshal.dump(shared))
  apart = { "args" => [1], "names" => [+"args", +"args"] }
  check.call "이 검사가 뜻이 있다: Marshal은 같은 내용도 객체를 함께 쓰는지에 따라 다르게 적는다",
    Marshal.dump(shared) != Marshal.dump(copied) && shared == copied
  check.call "같은 내용은 객체를 함께 쓰든 말든 같다고 한다",
    exact.call(shared) == exact.call(copied) && exact.call(shared) == exact.call(apart)
  big = 2**80
  check.call "큰 정수와 실수도 객체가 같은지와 무관하다", exact.call([big, big, 1e300, 1e300]) == exact.call([2**80, 2**80, 1e300, 10.0**300])

  # 값을 실어 나르기: 증명의 변수와 행동의 인자는 적어 두었다가 다음 블록에서 다시 만든다.
  encode = ->(value) { Proven::Values.encode(value, "검사") }
  carried = ->(value) { Proven::Values.decode(encode.call(value)) }
  durations = [15.minutes, 1.month, 1.day + 2.hours, 1.5.hours, ActiveSupport::Duration.build(90), -5.minutes, 0.seconds, 1.week, 2.5.seconds]
  same_duration = lambda do |back, duration|
    ActiveSupport::Duration === back && back.eql?(duration) && back.value.class == duration.value.class &&
      back.parts.to_a == duration.parts.to_a && back.parts.values.map(&:class) == duration.parts.values.map(&:class) &&
      back.variable? == duration.variable?
  end
  check.call "기간(15.minutes)은 값, 값의 종류, 부분들까지 그대로 돌아온다",
    durations.all? { |duration| same_duration.call(carried.call(duration), duration) }
  # What the ISO 8601 text of a duration cannot say: a third of a day (28,800
  # seconds and no parts - its text is "PT0S"), fractions, decimals, numbers
  # that are written with an exponent.
  odd = [1.day / 3, 1.week / 2, (1 / 3r).seconds, BigDecimal("1.5").minutes, 1e-9.seconds, (10**20).seconds, 1e20.seconds,
         1.month - 1.month + 0.5.seconds]
  check.call "나눈 기간(1.day / 3), 유리수·소수·아주 작거나 큰 수의 기간도 그대로 돌아온다(ISO 8601 글자로는 적지 못하는 것들)",
    odd.all? { |duration| same_duration.call(carried.call(duration), duration) } &&
      carried.call(1.day / 3).to_i == 28_800 && (carried.call(1.day / 3).parts.empty? && carried.call(1.day / 3).variable?) &&
      carried.call(3 / 7r) == 3 / 7r && carried.call(3 / 7r).instance_of?(Rational)
  decimals = [BigDecimal("9.99"), BigDecimal("-0.01"), BigDecimal("1e20"), BigDecimal("0"), BigDecimal("1") / 3]
  check.call "소수(BigDecimal)는 같은 수로 돌아온다. 같은 수는 같은 글자로 적히고(9.99와 9.990), 실수나 정수와는 다른 값이다",
    decimals.all? { |decimal| (back = carried.call(decimal)).instance_of?(BigDecimal) && back == decimal } &&
      exact.call(encode.call(BigDecimal("9.99"))) == exact.call(encode.call(BigDecimal("9.990"))) &&
      exact.call(encode.call(BigDecimal("9.99"))) != exact.call(encode.call(9.99)) &&
      exact.call(encode.call(BigDecimal("2"))) != exact.call(encode.call(2)) &&
      exact.call(encode.call(15.minutes)) != exact.call(encode.call(900))

  # 시각을 실어 나르기: 시각은 순간(나노초까지)과 함께 "어느 시간대의 시각인가"도 그대로 돌아온다.
  # 오프셋만 적어 두면 서머타임을 건너는 달력 계산(6개월 뒤 같은 시)이 한 시간 어긋난다.
  eastern = ActiveSupport::TimeZone["America/New_York"].local(2027, 1, 15, 9, 30, 0) + Rational(123_456_789, 1_000_000_000)
  back = carried.call(eastern)
  check.call "시간대를 아는 시각(TimeWithZone)은 같은 순간, 같은 시간대로 돌아오고, 달력으로 옮기면 같은 곳에 닿는다",
    back.is_a?(ActiveSupport::TimeWithZone) && back.time_zone.name == "America/New_York" && back == eastern && back.nsec == eastern.nsec &&
      back + 6.months == eastern + 6.months && (back + 6.months).hour == 9
  universal = Time.utc(2027, 1, 15, 9, 30, 0.5r)
  fixed = Time.new(2027, 1, 15, 9, 30, 0, "+09:00")
  seoul = Time.new(2027, 1, 15, 9, 30, 0, in: ActiveSupport::TimeZone["Asia/Seoul"])
  new_york = Time.new(2027, 1, 15, 9, 30, 0, in: TZInfo::Timezone.get("America/New_York"))
  local = Time.at(1_800_000_000, 5, :usec)
  check.call "UTC 시각, 오프셋만 아는 시각, 시간대 객체(Rails, TZInfo)가 붙은 시각, 이 기계의 시간대인 시각도 같은 순간과 같은 종류로 돌아온다",
    (back = carried.call(universal)).utc? && back == universal && back.subsec == universal.subsec &&
      (back = carried.call(fixed)) == fixed && back.utc_offset == 32_400 && back.zone.nil? &&
      (back = carried.call(seoul)) == seoul && back.zone.is_a?(ActiveSupport::TimeZone) && back.zone.name == "Asia/Seoul" &&
      (back = carried.call(new_york)) == new_york && back.zone.is_a?(TZInfo::Timezone) && back.zone.identifier == "America/New_York" &&
      (back = carried.call(local)) == local && !back.utc? && back.zone.is_a?(String) && back.zone == local.zone && back.usec == 5
  refuses = lambda do |value|
    encode.call(value)
    false
  rescue Proven::DefinitionError
    true
  end
  check.call "다시 만들면 달라질 값은 받지 않는다: 나노초보다 잘게 쪼개진 시각, 달력을 바꾼 날짜, Array의 서브클래스, 기본값이 있는 Hash",
    refuses.call(Time.at(0, Rational(1, 3), :nsec)) && refuses.call(Date.new(2027, 1, 1, Date::GREGORIAN)) &&
      refuses.call(Class.new(Array).new([1])) && refuses.call(Hash.new(0)) && refuses.call([1, Float::NAN]) &&
      !refuses.call(Date.new(2027, 1, 1)) && !refuses.call([{ "a" => [1.5, :b, nil] }])

  # 두 변수가 한 객체를 가리키면, 다음 블록에서도 한 객체다(테스트에서 @a와 @b가 같은 배열이면 한쪽에 덧붙인 것이 다른 쪽에서도 보인다).
  list = [1, 2]
  draft = +"draft"
  variables = { "@a" => list, "@b" => list, "@c" => { "k" => list, "t" => draft }, "@d" => [draft, "x".freeze, "x".freeze], "@e" => [1, 2] }
  groups = Proven::Values.aliases(variables, "검사")
  check.call "같은 배열·해시·문자열이 놓인 자리들을 찾는다(얼린 문자열과, 내용만 같은 다른 객체는 아니다)",
    groups.sort == [[["@a"], ["@b"], ["@c", 0]], [["@c", 1], ["@d", 0]]]
  copies = variables.transform_values { |value| carried.call(value) }
  apart_before = !copies["@a"].equal?(copies["@b"])
  Proven::Values.relink(groups, copies.method(:fetch), ->(name, value) { copies[name] = value })
  copies["@a"] << 3
  copies["@d"][0] << "!"
  check.call "따로따로 다시 만든 값들에서 그 자리들을 한 객체로 잇는다: 한 이름으로 덧붙인 것이 다른 이름으로도 보인다",
    apart_before && copies["@b"].equal?(copies["@a"]) && copies["@c"]["k"].equal?(copies["@a"]) && copies["@b"] == [1, 2, 3] &&
      copies["@c"]["t"] == "draft!" && copies["@e"] == [1, 2] && !copies["@e"].equal?(copies["@a"])
  knot = []
  knot << knot
  tied = begin
    Proven::Values.aliases({ "@a" => knot }, "검사")
    false
  rescue Proven::DefinitionError
    true
  end
  check.call "자기 자신을 담고 있는 배열은 받지 않는다", tied
  counted = Hash.new(0).merge!("a" => 1)
  kept = Proven::Values.plain(counted)
  made_up = begin
    Proven::Values.plain(Hash.new { 0 })
    false
  rescue Proven::Values::NotPlain
    true
  end
  check.call "걸음 전후에 읽는 값: 수를 세는 Hash(Hash.new(0))는 없는 키에 주는 답까지 베끼고, 블록으로 기본값을 만드는 Hash는 받지 않는다",
    kept == { "a" => 1 } && kept["없는 키"].zero? && !kept.equal?(counted) && made_up

  # 시각을 빼고 견주기: 걸음마다 1초를 두고 다시 걸을 때는 "시각 말고는 같은가"를 본다. 무엇이 시각인가.
  around = Time.utc(2026, 12, 23, 10, 5, 6).to_i
  timeline.around = around
  mark = timeline::MARK
  check.call "시각으로 친다: 글자로 적은 시각, 1970년부터 센 초·밀리초(수와 글자), 연월일시분초를 붙여 쓴 번호, Time 객체, 적어 둔 시각",
    timeline.timeless("2026-12-23 10:05:06.123456") == mark && timeline.timeless("sent 2026-12-23T10:05:07Z!") == "sent #{mark}!" &&
      timeline.timeless(around + 2) == mark && timeline.timeless((around + 2) * 1000) == mark && timeline.timeless(around + 0.25) == mark &&
      timeline.timeless("at #{around + 2}") == "at #{mark}" && timeline.timeless("20261223100506") == mark &&
      timeline.timeless("R-20261223100506-7") == "R-#{mark}-7" && timeline.timeless(20_261_223_100_507) == mark &&
      timeline.timeless("20261223100506123") == mark && timeline.timeless(Time.at(around)) == mark &&
      timeline.timeless([{ "k" => encode.call(Time.at(around).utc) }]) == [{ "k" => mark }]
  plain_values = ["20301223100506", "99991399100506", "id 12345678901234", "2026-12-23", 42, 1_000_000, around - (500 * 86_400), 1.5, :sym, nil]
  check.call "시각으로 치지 않는다: 400일 넘게 떨어진 때를 가리키는 수, 날짜가 될 수 없는 수, 날짜만 적은 글자, 작은 수",
    plain_values.all? { |value| timeline.timeless(value) == value }
  timeline.around = nil
  check.call "기준이 되는 때를 받지 않은 프로세스는 수를 시각으로 치지 않는다(글자로 적은 시각만 뺀다)",
    timeline.timeless(around + 2) == around + 2 && timeline.timeless("20261223100506") == "20261223100506" &&
      timeline.timeless("2026-12-23 10:05:06") == mark

  # Rails가 서명한 토큰(generate_token_for, signed_id(expires_in:))에는 만료 시각이 밀리초까지 들어 있다.
  # 다이제스트처럼, 걷는 내내 탐색 때의 값 하나와 일대일로 짝을 이룰 때만 같은 것으로 본다.
  signed = ->(payload) { "#{[payload].pack("m0")}--#{Digest::SHA256.hexdigest(payload)}" }
  first_token = signed.call(%({"exp":"2026-12-23T10:05:06.123Z"}))
  second_token = signed.call(%({"exp":"2026-12-23T10:05:07.124Z"}))
  third_token = signed.call(%({"exp":"2026-12-23T10:05:08.125Z"}))
  pairs = [{}, {}]
  check.call "서명된 토큰은 서로를 대신할 수 있다: 짝이 한결같을 때만, 그리고 토큰이 아닌 글자는 그대로 같아야 한다",
    timeline::SIGNED.match?(first_token) && !timeline::SIGNED.match?("plain--text") &&
      timeline.alike?(["t", first_token], ["t", second_token], pairs) && timeline.alike?({ "k" => first_token }, { "k" => second_token }, pairs) &&
      !timeline.alike?([first_token], [third_token], pairs) && !timeline.alike?([third_token], [second_token], pairs) &&
      !timeline.alike?(["a", first_token], ["b", second_token], [{}, {}])

  # 다른 방식으로(느린 시계로, 걸음마다 1초를 두고) 다시 걸어서 달랐을 때, 그 방식 탓인가.
  blame = lambda do |usual, again|
    Proven::Explorer.allocate.send(:otherwise, ["달랐습니다.", [:step]], usual, again, "걸음마다 그 앞에 1초를 두고", :passing, "까닭").kind
  end
  check.call "다르게 걸어서 달랐던 것은, 같은 방식으로 한 번 더 걸어도 다르고 탐색 때처럼 걸으면 같을 때만 그 방식 탓으로 돌린다",
    blame.call(nil, ["또 달랐습니다.", [:step]]) == :passing && blame.call(nil, nil) == :unrepeatable &&
      blame.call(["탐색 때처럼 걸어도 달랐습니다.", [:step]], ["또 달랐습니다.", [:step]]) == :unrepeatable

  # 찾은 것(반례, 증거)은 한 번 다시 실행해 같았다고 재현으로 치지 않는다. 실행마다 달라지는 것(뽑힌 수, 만든 토큰)에 달린 일은 그 몫만큼
  # 다시 나타나기 때문이다. 새 프로세스에서 스무 번 실행해서 스무 번 모두 같아야 하고, 한 번이라도 다르면 거기서 멈춘다.
  # (다시 실행하는 일 자체는 여기서 흉내 낸다: 차례대로 정해 준 결과를 돌려준다.)
  confirming = lambda do |shows, ending = :ok, expected = [1, :false]|
    explorer = Proven::Explorer.allocate
    explorer.instance_variable_set(:@problems, [])
    made = 0
    explorer.define_singleton_method(:from_scratch) do |_finding, _ending, _expected, &_pace|
      made += 1
      [Proven::Verdict::Trace.new([], nil, nil, shows.fetch(made - 1) { shows.last }), [], 0]
    end
    explorer.define_singleton_method(:keeps_pace) { |*| nil }
    trace = explorer.send(:rerun, Proven::Explorer::Finding.new([], nil, nil), ending, expected)
    [trace.reproduced, trace.runs, made]
  end
  draw = ["rand", "app/models/roll.rb:3"]
  check.call "찾은 것은 새 프로세스에서 스무 번 실행해 스무 번 모두 같아야 재현으로 친다(한 번이라도 다르면 거기서 멈추고, 재현이 아니다). 문제나 오류가 난 자리를 보이려는 실행은 한 번이면 된다",
    confirming.call([true]) == [true, [20, 20], 20] && confirming.call([true, true, false, true]) == [false, [2, 3], 3] &&
      confirming.call([true, false]) == [false, [1, 2], 2] && confirming.call([false]) == [false, nil, 1] &&
      confirming.call([true], nil, nil) == [true, nil, 1] && confirming.call([true], :ok, [1, :error]) == [true, nil, 1] &&
      Proven::Explorer::CONFIRMING_RUNS == 20
  # 실제 실행 하나가 보인 것을 다시 실행하니 매번 같지는 않았으면(첫 번째에 달랐어도), 그 성질은 운에 달린 것이다: 그 뒤의 어떤 실제 실행도
  # 그 성질을 확정하지 못한다(다시 실행해 보지도 않는다). 깨지는 실행마다 기회를 주면 운에 달린 일도 언젠가는 스무 번을 채운다.
  closed = lambda do |fickle, traces|
    explorer = Proven::Explorer.allocate
    explorer.instance_variable_set(:@fickle, fickle)
    explorer.instance_variable_set(:@traces, traces)
    made = 0
    explorer.define_singleton_method(:from_scratch) { |*| made += 1 }
    asked = [1, 2, 3, 4].map { |key| explorer.send(:closed?, key) }
    [asked, explorer.send(:adopt, 1, Proven::Explorer::Finding.new([], nil, nil)), explorer.send(:adopt, 2, Proven::Explorer::Finding.new([], nil, nil)), made]
  end
  shown = ->(reproduced, runs) { Proven::Verdict::Trace.new([], nil, nil, reproduced, nil, nil, nil, nil, nil, runs) }
  check.call "그 확인은 성질마다 한 번이다: 실제 실행이 보였다가 다시 실행하니 매번 같지는 않았던 성질, 탐색이 찾은 것이 다시 나타났다가 매번은 아니었던 성질은 닫힌다(다시 실행하지도 않는다). 첫 재현에서 달랐던 탐색의 발견은 닫지 않는다",
    closed.call({ 1 => [nil, nil, draw] }, { 2 => shown.call(false, [3, 4]), 3 => shown.call(true, [20, 20]), 4 => shown.call(false, nil) }) ==
      [[true, true, false, false], false, false, 0]
  # 스무 번 모두 같았던 실행이 다른 방식(걸음마다 1초를 두고, 느린 시계로)으로는 달랐을 때: 그 방식으로 두 번 더 실행해서 한 번이라도
  # 같으면 방식이 아니라 뽑힌 수 탓이다(그리고 그 실행은 매번 같지는 않은 실행이다). 두 번 다 다르면 방식 탓이다.
  other_way = lambda do |runs, shows|
    trace = Proven::Verdict::Trace.new([], nil, nil, true, nil, nil, nil, nil, nil, runs)
    said = Proven::Explorer.allocate.send(:by_chance?, trace) { shows.shift }
    [said, trace.reproduced, trace.runs]
  end
  check.call "스무 번 모두 같았던 실행이 다른 방식으로 한 번 달랐을 때, 그 방식으로 두 번 더 실행해 한 번이라도 같으면 운 탓으로(매번 같지는 않은 실행), 두 번 다 다르면 그 방식 탓으로 본다",
    other_way.call([20, 20], [false, true]) == [true, false, [21, 23]] && other_way.call([20, 20], [true, true]) == [true, false, [22, 23]] &&
      other_way.call([20, 20], [false, false]) == [false, true, [20, 20]] && other_way.call(nil, [true, true]) == [false, true, nil]

  # 걸음마다 1초를 두는 재확인을 건너뛰어도 되는 세계: 아무 때나 밟을 수 있고, 1초만 보내고, 다른 것은 바꾸지 않는 걸음이 있는 세계.
  node = Proven::Explorer::Node
  transition = Proven::Explorer::Transition
  step = Proven::Runtime::Step
  ok = Proven::Runtime::Outcome.new(:ok)
  failed = Proven::Runtime::Outcome.new(:failed)
  states = [0, 1, 2].product(%i[a b]).each_with_index.map { |key, id| node.new(id, nil, nil, nil, key) }
  waits = lambda do |&leads|
    moves = states.flat_map do |state|
      leads.call(*state.key).map { |taken, outcome, key| transition.new(state.id, taken, outcome, key) }
    end
    explorer = Proven::Explorer.allocate
    explorer.instance_variable_set(:@nodes, states)
    explorer.instance_variable_set(:@transitions, moves)
    explorer.send(:waits_at_will)
  end
  wait = step.new(:wait, {})
  work = ->(second) { [step.new(:work, {}), ok, [second, :b]] }
  check.call "1초를 보내는 걸음이 모든 상태에서 다른 것을 바꾸지 않고 밟히면 알아본다(범위 밖으로 나가는 마지막 한 번도, 어느 때부터 멈추는 것도)",
    waits.call { |second, rest| [[wait, ok, [second + 1, rest]], work.call(second)] } == [["wait"], 1] &&
      waits.call { |second, rest| [[wait, ok, [second < 2 ? second + 1 : second, rest]], work.call(second)] } == [["wait"], 1]
  long = step.new(:wait, { "seconds" => 60 })
  short = step.new(:wait, { "seconds" => 1 })
  check.call "1초보다 길게 보내는 걸음만 있으면 건너뛰지 않는다(가장 짧은 것이 몇 초인지 알려 준다). 인자에 따라 1초를 보내는 걸음이 있으면 건너뛴다",
    waits.call { |second, rest| [[wait, ok, [second + 60, rest]], work.call(second)] } == [nil, 60] &&
      waits.call { |second, rest| [[long, ok, [second + 60, rest]], [short, ok, [second + 1, rest]], work.call(second)] } == [["wait"], 1]
  check.call "기다리는 걸음이 아니다: 멈췄다가 다시 가는 것, 어떤 상태에서는 밟을 수 없는 것, 다른 것도 바꾸는 것, 실패하는 것, 시간이 흐르지 않는 것",
    waits.call { |second, rest| [[wait, ok, [second.zero? ? second : second + 1, rest]], work.call(second)] }.nil? &&
      waits.call { |second, rest| rest == :a ? [[wait, ok, [second + 1, rest]], work.call(second)] : [work.call(second)] }.nil? &&
      waits.call { |second, _| [[wait, ok, [second + 1, :b]], work.call(second)] }.nil? &&
      waits.call { |second, rest| [[wait, second == 1 ? failed : ok, [second + 1, rest]], work.call(second)] }.nil? &&
      waits.call { |second, rest| [[wait, ok, [second, rest]], work.call(second)] }.nil?

  # 다른 프로그램을 실행하는 문들. 앱의 코드가(이 프로세스에서는 Rails.root 아래의 파일이) 어느 문으로 실행하든 알아채고,
  # 실행 자체는 그대로 된다. 앱 밖의 코드(이 파일)가 실행한 것은 적지 않는다.
  doors = Rails.root.join("tmp", "proven_doors_#{Process.pid}.rb")
  File.write(doors, <<~'RUBY')
    require "open3"
    module ProvenDoors
      def self.backtick = `echo hi`
      def self.system_call = system("true")
      def self.system_failing = system("false")
      def self.kernel_system = Kernel.system({ "PROVEN_DOOR" => "1" }, "test -n \"$PROVEN_DOOR\"", exception: true)
      def self.spawned = Process.wait2(spawn("true", out: File::NULL)).last.success?
      def self.process_spawn = Process.wait2(Process.spawn("true")).last.success?
      def self.popen = IO.popen(["echo", "hi"], &:read)
      def self.open3 = Open3.capture2("echo", "hi").first
      # ($? is where the caller looks for how the program ended.)
      def self.backtick_status = [`sh -c "exit 3"`, $?.exitstatus]
      def self.system_status = [system("sh", "-c", "exit 4"), $?.exitstatus]
      # The other roads Ruby has.
      def self.kernel_backtick = Kernel.send(:`, "echo hi")
      def self.open_pipe = open("|echo hi", &:read)
      def self.io_read_pipe = IO.read("|echo hi")
      def self.io_readlines_pipe = IO.readlines("|echo hi")
      def self.io_foreach_pipe = IO.foreach("|echo hi").to_a
      def self.pty
        require "pty"
        said = +""
        PTY.spawn("echo", "hi") do |reader, _writer, pid|
          said << reader.gets.to_s
          Process.wait(pid)
        end
        said.strip
      end
      def self.forked = Process.wait2(fork { exit!(0) }).last.success?
      # Reading a file is no program run, by whatever name.
      def self.reads = [File.read(__FILE__).size, IO.read(__FILE__).size, IO.foreach(__FILE__).first, IO.foreach(__FILE__).inspect, open(__FILE__, &:gets)]
    end
  RUBY
  begin
    load doors.to_s
    through = lambda do |door|
      clock = Proven::Clock.new
      clock.set(Time.now)
      begin
        value = door.call
        [clock.program, value]
      ensure
        clock.release
      end
    end
    expected = {
      backtick: ["echo hi", "hi\n"], system_call: ["true", true], system_failing: ["false", false],
      kernel_system: ["test -n \"$PROVEN_DOOR\"", true], spawned: ["true", true], process_spawn: ["true", true],
      popen: ["echo hi", "hi\n"], open3: ["echo hi", "hi\n"],
      backtick_status: ["sh -c \"exit 3\"", ["", 3]], system_status: ["sh -c exit 4", [false, 4]]
    }
    check.call "앱의 코드가 다른 프로그램을 실행하면 어느 문으로든(`…`, system, spawn, Process.spawn, IO.popen, Open3) 알아채고, 실행은 그대로 된다",
      expected.all? { |door, (words, value)|
        program, returned = through.call(-> { ProvenDoors.public_send(door) })
        program && program[0].start_with?("#{doors}:") && program[1] == words && program[2] == :program && returned == value
      }
    roads = {
      kernel_backtick: ["echo hi", "hi\n"], open_pipe: ["echo hi", "hi\n"], io_read_pipe: ["echo hi", "hi\n"],
      io_readlines_pipe: ["echo hi", ["hi\n"]], io_foreach_pipe: ["echo hi", ["hi\n"]], pty: ["echo hi", "hi"]
    }
    check.call "다른 길로 실행해도 알아챈다: Kernel.`, open(\"|…\"), IO.read·readlines·foreach(\"|…\"), PTY.spawn",
      roads.all? { |door, (words, value)|
        program, returned = through.call(-> { ProvenDoors.public_send(door) })
        program && program[0].start_with?("#{doors}:") && program[1] == words && program[2] == :program && returned == value
      }
    forked, born = through.call(-> { ProvenDoors.forked })
    check.call "앱의 코드가 프로세스를 가르면(fork) 알아챈다. Proven이 가른 것은 적지 않는다",
      forked && forked[0].start_with?("#{doors}:") && forked[2] == :fork && born == true &&
      through.call(-> { Process.wait2(fork { exit!(0) }).last.success? }) == [nil, true]
    read, got = through.call(-> { ProvenDoors.reads })
    check.call "파일을 읽는 것은 프로그램을 실행하는 것이 아니다(File.read, IO.read, IO.foreach, open). 블록 없는 IO.foreach가 주는 것도 그대로다",
      read.nil? && got[0] == got[1] && got[0].positive? && got[2].is_a?(String) && got[3] == %(#<Enumerator: IO:foreach(#{doors.to_s.inspect})>) &&
      got[4] == got[2]
    check.call "앱 밖의 코드가 실행한 프로그램은 적지 않는다",
      through.call(-> { system("true") }) == [nil, true] && through.call(-> { Open3.capture2("echo", "hi").first }) == [nil, "hi\n"]
    check.call "문은 한 번 서면 그대로 서 있다. 세계가 끝난 뒤에는 Ruby가 하던 대로 답하고, 누가 부를 수 있는지도 그대로다",
      Proven::Clock.keeping.nil? && ProvenDoors.backtick == "hi\n" && ProvenDoors.system_call == true &&
      Kernel.instance_method(:system).owner == Kernel && Kernel.private_method_defined?(:system) && Kernel.private_method_defined?(:`) &&
      !Object.new.respond_to?(:system) && Process.method(:spawn).owner == Process.singleton_class && IO.method(:popen).owner == IO.singleton_class
  ensure
    File.delete(doors) if File.exist?(doors)
  end

  # 앱이 부팅하는 동안과 증명 파일을 읽는 동안에는 시계의 문에 듣는 메서드가 걸려 있다(Clock.overhear). 그때 문을 쥔 것은
  # (Time.method(:now)를 상수에 담기, alias, 그 위에 제 메서드를 얹기 - Timecop이 읽힐 때 그렇게 한다) 그 뒤에도 답해야 하고,
  # 세계 안에서는 그 세계의 시계로 답해야 하며, 얹은 것은 치우면 안 된다.
  Proven::Clock.stand
  untouched = Time.method(:now)
  Time.singleton_class.send(:alias_method, :proven_check_untouched, :now)
  near = ->(time) { (time.to_time - Time.proven_check_untouched).abs < 5 }
  begin
    held = {}
    Proven::Clock.overhear(nil, [], []) do
      held[:now] = Time.method(:now)
      held[:new] = Time.method(:new)
      held[:today] = Date.method(:today)
      held[:datetime] = DateTime.method(:now)
      Time.singleton_class.send(:alias_method, :proven_check_alias, :now)
    end
    check.call "듣는 동안 쥔 시계의 문(메서드 객체, alias)은 듣기가 끝난 뒤에도 답한다: 운영체제의 시계로",
      near.call(held[:now].call) && near.call(held[:new].call) && held[:today].call == Date.today && near.call(held[:datetime].call) &&
      near.call(Time.proven_check_alias) && held[:new].call(2030, 1, 1).year == 2030 && held[:now].call(in: "+09:00").utc_offset == 32_400
    check.call "듣는 것은 문을 건드리지 않는다: 듣기 전과 같은 메서드이고, Time에 new가 따로 생기지 않는다",
      Time.method(:now) == untouched && !Time.singleton_class.instance_methods(false).include?(:new)

    clock = Proven::Clock.new
    clock.set(Time.utc(2030, 1, 1))
    begin
      answers = [held[:now].call, Time.proven_check_alias, held[:new].call, Time.now]
      in_world = answers.all? { |time| time.year == 2030 } && answers.each_cons(2).all? { |earlier, later| later > earlier } &&
                 held[:today].call == Date.new(2030, 1, 1) && held[:datetime].call.year == 2030 &&
                 held[:now].call(in: "+09:00").utc_offset == 32_400 && held[:new].call(2031, 1, 1).year == 2031
      quiet = clock.disturbed.nil?
    ensure
      clock.release
    end
    check.call "세계 안에서는 쥔 문도 그 세계의 시계로 답한다(읽을 때마다 흐른다)", in_world && quiet
    check.call "세계가 끝나면 쥔 문은 다시 운영체제의 시계로 답한다", near.call(held[:now].call) && near.call(Time.proven_check_alias)

    # 시계를 감싸는 도구가 하는 일: 문을 다른 이름으로 쥐고 그 위에 제 메서드를 얹는다. 멈춰 둔 시각이 있으면 그것을 답한다.
    stopped = nil
    Proven::Clock.overhear(nil, [], []) do
      Time.singleton_class.send(:alias_method, :proven_check_under, :now)
      Time.define_singleton_method(:now) { |**options| stopped || proven_check_under(**options) }
    end
    check.call "듣는 동안 누가 문 위에 얹은 메서드는 치우지 않는다(그 밑에서 듣던 메서드는 답을 넘겨준다)",
      Time.method(:now).source_location&.first == __FILE__ && near.call(Time.now) && near.call(Time.proven_check_under)
    clock = Proven::Clock.new
    clock.set(Time.utc(2030, 1, 1))
    begin
      ours = Time.now.year == 2030 && Time.proven_check_under.year == 2030 && clock.disturbed.nil?
      stopped = Time.at(0)
      moved = clock.disturbed
      heeded = Time.now.year == 1970
      stopped = nil
      settled = clock.disturbed.nil? && Time.now.year == 2030
    ensure
      clock.release
    end
    check.call "그 도구를 읽어 둔 앱에서도 세계의 시각은 Proven의 시계에서 온다(도구는 그 위에 얹혀 있다). 도구가 시간을 멈추면 앱은 실제로 그렇듯 " \
               "멈춘 시각을 보고, 멈춘 채로 있으면 알아채며, 풀고 나면 문제 삼지 않는다",
      ours && moved == :moved && heeded && settled
    # 세계가 시작된 뒤에 문 위에 다른 메서드를 얹고 되돌리지 않은 것(Rails의 travel_to를 다른 객체에서 부른 것)도 알아챈다.
    clock = Proven::Clock.new
    clock.set(Time.utc(2030, 1, 1))
    begin
      Time.singleton_class.send(:alias_method, :proven_check_stubbed, :now)
      Time.define_singleton_method(:now) { |**| Time.at(0) }
      replaced = clock.disturbed
      Time.singleton_class.send(:alias_method, :now, :proven_check_stubbed)
      Time.singleton_class.send(:remove_method, :proven_check_stubbed)
      back = clock.disturbed.nil? && Time.now.year == 2030
    ensure
      clock.release
    end
    check.call "세계가 시작된 뒤에 문 위에 다른 시계를 걸어 둔 채면 알아채고(travel_to를 다른 객체에서 부른 것), 걷어 내면 문제 삼지 않는다",
      replaced == :replaced && back

    # 세계가 시작되기 전에 쥐어 둔 다른 문들도 문 그 자체다(문은 앱이 부팅하기 전에 한 번 서고 그대로 있다). 하던 대로 동작하고,
    # 세계 안에서는 그것으로 한 일도 들린다.
    before = { gettime: Process.method(:clock_gettime), mtime: File.method(:mtime), sleep: method(:sleep), system: method(:system) }
    clock = Proven::Clock.new
    clock.set(Time.utc(2030, 1, 1))
    begin
      as_ever = before[:gettime].call(Process::CLOCK_REALTIME) < Time.utc(2029, 1, 1).to_f && before[:mtime].call(__FILE__).year < 2030 &&
                before[:sleep].call(0).zero? && before[:system].call("true") == true
      heard = clock.wall.to_s.start_with?("#{__FILE__}:")
    ensure
      clock.release
    end
    check.call "세계가 시작되기 전에 쥐어 둔 다른 문들(Process.clock_gettime, File.mtime, sleep, system)도 하던 대로 동작하고, 세계 안에서 들린다",
      as_ever && heard
  ensure
    Time.singleton_class.send(:alias_method, :now, :proven_check_untouched)
    %i[proven_check_untouched proven_check_alias proven_check_under].each do |name|
      Time.singleton_class.send(:remove_method, name) if Time.singleton_class.method_defined?(name)
    end
  end

  # 세계 안에서도 문들은 앱에게 같은 모양으로 답해야 한다: 어느 클래스의 것을 돌려주는지, 누가 부를 수 있는지, 잘못 부르면
  # 무엇이 나는지. (값은 다르다: 세계의 시각은 2030년이다.) Time을 상속한 앱의 클래스는 제 클래스의 것을 받고 제 initialize를
  # 거치며, method_missing으로 답하는 객체(config.x에 든 것들)는 sleep·system·rand 같은 이름을 여전히 제 것으로 받는다.
  shapes = Rails.root.join("tmp", "proven_shapes_#{Process.pid}.rb")
  File.write(shapes, <<~'RUBY')
    module ProvenShapes
      class Stamp < Time; end

      class Custom < Time
        attr_reader :by

        def initialize(*arguments, by: nil, **options)
          super(*arguments, **options)
          @by = by || :nobody
        end
      end

      class Day < Date; end
      class Moment < DateTime; end

      class Ghost
        def method_missing(name, *) = [:ghost, name]
        def respond_to_missing?(*) = true
      end

      def self.raised
        yield
        nil
      rescue Exception => error # rubocop:disable Lint/RescueException
        error.class
      end

      def self.all
        ghost = Ghost.new
        plain = Object.new
        {
          "Time.now" => [Time.now.class, Time.now.zone, Time.now(in: "+09:00").utc_offset, Time.now(in: "UTC").utc?],
          "Time.new" => [Time.new.class, Time.new.zone, Time.new(in: "+09:00").utc_offset, Time.new(2001, 2, 3).month, Time.new(precision: 3).class],
          "Date.today" => [Date.today.class, Date.today(Date::GREGORIAN).start, DateTime.now.class, DateTime.now(Date::ENGLAND).start,
                           DateTime.now.offset == Rational(Time.now.utc_offset, 86_400)],
          "Stamp" => [Stamp.now.class, Stamp.now.zone, Stamp.now(in: "+09:00").utc_offset, Stamp.new.class, Stamp.new.zone,
                      Stamp.new(in: "+09:00").utc_offset, Stamp.new(2001).year],
          "Custom" => [Custom.now.class, Custom.now.by, Custom.new.class, Custom.new.by, Custom.new(by: :me).by,
                       Custom.new(in: "+09:00").utc_offset, Custom.new(2001, by: :me).year],
          "Day and Moment" => [Day.today.class, Moment.now.class, raised { Moment.today }, raised { DateTime.today }],
          "who may call" => %i[sleep system spawn ` rand].map { |name| [plain.respond_to?(name), Kernel.private_method_defined?(name), Kernel.respond_to?(name)] },
          "initialize" => [Time.private_method_defined?(:initialize), Time.new.respond_to?(:initialize)],
          "ghost" => %i[sleep system spawn ` rand].map { |name| ghost.public_send(name) },
          "sleep" => [sleep(0), Kernel.sleep(0), raised { sleep(-1) }, raised { sleep("x") }, raised { sleep(1, 2) }],
          "programs" => [system("true"), system("exit 3"), $?.exitstatus, system("proven-no-such-program"), `echo hi`,
                         raised { system("proven-no-such-program", exception: true) }],
          "wrong calls" => [raised { Time.now(1) }, raised { Time.now(on: 1) }, raised { Time.new(in: "nowhere") }, raised { Time.now(in: "nowhere") },
                            raised { Date.today(1, 2) }, raised { DateTime.now(1, 2) }],
          "system clock" => [Process.clock_gettime(Process::CLOCK_MONOTONIC).class, Process.clock_gettime(Process::CLOCK_REALTIME, :millisecond).class,
                             raised { Process.clock_gettime(:nothing) }],
          "files" => [File.mtime(__FILE__).class, File.stat(__FILE__).mtime.class, File.open(__FILE__, &:mtime).class,
                      raised { File.mtime("/proven/no/such/file") }],
          "chance" => [rand.class, rand(3).class, rand(1..2).class, Random.rand(1.5).class, Random.new(1).rand(10), [1, 2, 3].sample.class,
                       [1, 2, 3].shuffle(random: Random.new(1)), [].sample, [3, 4].sample(5, random: Random.new(2)), raised { rand(1, 2) },
                       Random.new(3).seed, Random.new(3).random_number(10), Random.new(3).rand(1.5).class, Random.new(3).rand(2..4),
                       Random.new.class, Random.new(3) == Random.new(3), raised { Random.new(3).rand(-1) }, Random.new(3).bytes(2).bytesize,
                       Random.new(3).respond_to?(:rand), Random.new(3).dup.rand(10), Marshal.load(Marshal.dump(Random.new(3))).rand(10)]
        }
      end
    end
  RUBY
  # 생성기(Random의 인스턴스)가 내는 수는, 그 생성기가 문을 지켜보는 동안 씨앗을 받아 만들어진 것이 아니면 무작위다.
  # 앱의 코드가(이 프로세스에서는 Rails.root 아래의 파일이) 뽑을 때만 듣는다. 값은 그대로다.
  dice = Rails.root.join("tmp", "proven_dice_#{Process.pid}.rb")
  File.write(dice, <<~'RUBY')
    module ProvenDice
      EARLY = Random.new(5) # made before anybody watches
      def self.early = EARLY.rand(1000)
      def self.early_number = EARLY.random_number(1000)
      def self.early_seed = EARLY.seed
      def self.early_sample = (1..1000).to_a.sample(random: EARLY)
      def self.early_shuffle = (1..10).to_a.shuffle(random: EARLY)
      def self.seeded = Random.new(5).rand(1000)
      def self.seeded_sample = (1..1000).to_a.sample(random: Random.new(5))
      def self.seeded_seed = Random.new(5).seed
      def self.unseeded = Random.new.rand(1000).class
      def self.kept = (@kept ||= Random.new(5)).rand(1000)

      # Draws that reach the door through other hands (review 7).
      Deck = Struct.new(:cards) do
        extend Forwardable
        def_delegator :cards, :sample, :pick
        delegate_missing_to :cards
      end
      def self.by_try = [7].try(:sample)
      def self.by_then = [7].then(&:sample)
      def self.by_forwardable = Deck.new([7]).pick
      def self.by_missing = Deck.new([7]).shuffle.size
      def self.early_bytes = EARLY.bytes(2).size
      def self.early_hex = EARLY.hex(2).size
      def self.class_bytes = Random.bytes(2).size
      def self.clock_seed = Random.new(Time.now.to_i).rand(1000).class
      def self.milli_seed = Random.new((Time.now.to_f * 1000).to_i).rand(1000).class
      def self.sown = [Random.new(77).rand(1000), Random.new(78).rand(1000)]
      def self.reseed = srand(srand).class

      # A Random of the app's own: what its new takes is no seed.
      class Sided < Random
        def initialize(sides)
          super()
          @sides = sides
        end

        def roll = rand(@sides)
      end

      class Loaded < Random
        def initialize(sides, seed)
          super(seed)
          @sides = sides
        end

        def roll = rand(@sides)
      end
      def self.sided = Sided.new(6).roll.class
      def self.loaded = Loaded.new(6, 5).roll
      def self.chained = [rand(1), Random.new_seed.class, [7].sample, [7].sample(random: Random.new(3)), [8, 9].shuffle.size]
      def self.held(method) = method.call(1)
      def self.keep = (@pair = [Random.new(7), Random.new])
      def self.pair = @pair
      def self.draw(generator) = generator.rand(1000)
      def self.pick(generator) = [1, 2, 3].sample(random: generator)
    end
  RUBY
  begin
    load dice.to_s
    twin = Random.new(5)
    expected = { early: twin.rand(1000), early_number: twin.random_number(1000), early_seed: 5, early_sample: (1..1000).to_a.sample(random: twin),
                 early_shuffle: (1..10).to_a.shuffle(random: twin), seeded: Random.new(5).rand(1000),
                 seeded_sample: (1..1000).to_a.sample(random: Random.new(5)), seeded_seed: 5, unseeded: Integer,
                 sided: Integer, loaded: Random.new(5).rand(6) }
    Proven::Chance.install
    heard = Hash.new { |hash, door| hash[door] = [] }
    answers = {}
    begin
      expected.each_key do |door|
        Proven::Chance.listener = ->(what, place) { heard[door] << what if place.start_with?("#{dice}:") }
        answers[door] = ProvenDice.public_send(door)
      end
      # 같은 블록 안에서는 씨앗을 준 생성기다. 다음 블록이 시작되면(Chance.forget) 몇 번째 수인지 모르는 생성기다.
      Proven::Chance.listener = ->(what, place) { heard[:kept] << what if place.start_with?("#{dice}:") }
      kept = [ProvenDice.kept, ProvenDice.kept]
      Proven::Chance.forget
      kept << ProvenDice.kept
      twin = Random.new(5)
      kept_as_ever = kept == [twin.rand(1000), twin.rand(1000), twin.rand(1000)]
      Proven::Chance.listener = ->(what, _place) { heard[:outside] << what }
      outside = [ProvenDice::EARLY.rand(10), Random.new.rand(10)].size
    ensure
      Proven::Chance.listener = nil
    end
    check.call "씨앗을 모르는 생성기(문을 지켜보기 전에 만든 것, 씨앗 없이 만든 것)가 내는 수는 무작위로 듣고, 씨앗을 주어 만든 생성기의 수는 듣지 않는다",
      heard.slice(:early, :early_number, :early_seed, :early_sample, :early_shuffle, :unseeded, :sided) == {
        early: ["Random#rand"], early_number: ["Random#random_number"], early_seed: ["Random#seed"], early_sample: ["sample"],
        early_shuffle: ["shuffle"], unseeded: ["Random.new", "Random#rand"], sided: ["Random.new", "Random#rand"]
      } && %i[seeded seeded_sample seeded_seed loaded].none? { |door| heard.key?(door) }
    check.call "들어도 뽑히는 수는 그대로다(같은 씨앗의 생성기가 내는 차례 그대로)", answers == expected
    check.call "씨앗을 주어 만든 생성기도 그 블록이 끝난 뒤에 뽑으면 무작위로 듣는다(몇 번째 수인지가 상태에 없다)",
      heard[:kept] == ["Random#rand"] && kept_as_ever
    check.call "앱 밖의 코드가 생성기로 뽑은 수는 적지 않는다", outside == 2 && heard[:outside].empty?
    # 일곱 번째 검토: 뽑는 문에 다른 손을 거쳐 닿는 것, 수가 아닌 것을 받는 것, 시계에서 온 씨앗, srand.
    handed = %i[by_try by_then by_forwardable by_missing early_bytes early_hex class_bytes clock_seed milli_seed sown reseed]
    lines = {}
    begin
      handed.each do |door|
        Proven::Chance.forget
        Proven::Chance.listener = lambda do |what, place|
          heard[door] << what if place.start_with?("#{dice}:")
          (lines[door] ||= []) << File.readlines(dice.to_s)[place.split(":").last.to_i - 1].to_s[/def self\.(\w+)/, 1] if place.start_with?("#{dice}:")
        end
        answers[door] = ProvenDice.public_send(door)
        answers[:seeds] = Proven::Chance.seeds.map(&:first) if door == :sown
        answers[:timed] = Proven::Chance.timed&.first(2) if door == :milli_seed
      end
    ensure
      Proven::Chance.listener = nil
    end
    check.call "다른 손을 거쳐 뽑은 것도 앱이 뽑은 것으로 듣고, 뽑으라고 한 앱의 줄을 적는다(try, then(&:sample), Forwardable, delegate_missing_to)",
      heard.slice(:by_try, :by_then, :by_forwardable, :by_missing) ==
        { by_try: ["sample"], by_then: ["sample"], by_forwardable: ["sample"], by_missing: ["shuffle"] } &&
      lines.slice(:by_try, :by_then, :by_missing) == { by_try: ["by_try"], by_then: ["by_then"], by_missing: ["by_missing"] }
    check.call "씨앗을 모르는 생성기에서 바이트·16진 글자를 받는 것도, Random.bytes도 무작위로 듣는다",
      heard.slice(:early_bytes, :early_hex, :class_bytes) ==
        { early_bytes: ["Random#bytes"], early_hex: ["Random#bytes"], class_bytes: ["Random.bytes"] } &&
      answers.slice(:early_bytes, :early_hex, :class_bytes) == { early_bytes: 2, early_hex: 4, class_bytes: 2 }
    now = Time.now
    readings = [now.to_i, (now.to_f * 1000).to_i, (now.to_f * 1_000_000).to_i, (now.to_r * 1_000_000_000).to_i, now.to_f, now.to_i - 86_400 * 300]
    others = [now.usec, 42, 0, -5, now.to_i - 86_400 * 500, now.to_i * 7, nil, "12", now, 2**80]
    check.call "씨앗이 지금 시각(1970년부터 센 초·밀리초·마이크로초·나노초)이면 씨앗 없이 만든 생성기처럼 무작위로 듣는다. 다른 수는 시각으로 치지 않는다",
      heard.slice(:clock_seed, :milli_seed) ==
        { clock_seed: ["Random.new(시각)", "Random#rand"], milli_seed: ["Random.new(시각)", "Random#rand"] } &&
      answers[:timed].to_a.first == "Random.new(시각)" && answers[:timed].to_a.last.to_s.start_with?("#{dice}:") &&
      readings.all? { |number| Proven::Clock.reading?(number) } && others.none? { |number| Proven::Clock.reading?(number) }
    check.call "앱이 생성기에 준 씨앗은 걸음의 결과에 넣으려고 적어 둔다(씨앗을 준 생성기의 수는 여전히 듣지 않는다)",
      !heard.key?(:sown) && answers[:seeds] == %w[77 78] && answers[:sown] == [Random.new(77).rand(1000), Random.new(78).rand(1000)]
    check.call "srand는 무작위로 듣는다(돌려주는 것이 Ruby가 뽑아 둔 씨앗이고, 뒤에 뽑는 수가 그 프로세스에서 몇 번째인지에 달린다)",
      heard[:reseed] == %w[srand srand] && answers[:reseed] == Integer
    # 물려받은 생성기 - 이 프로세스가 갈라져 나오기 전에 만들어진 것 - 에서 앱이 뽑았는지를 안다. Proven의 프로세스들은 그런 생성기를 모두 같은
    # 자리에서 물려받으므로, 거기서 뽑은 실행은 다시 실행해 같게 나와도 재현으로 치지 않는다.
    forked = lambda do |&work|
      reader, writer = IO.pipe
      child = fork do
        reader.close
        writer.write(Marshal.dump(work.call))
        writer.close
        exit!(0)
      end
      writer.close
      answer = Marshal.load(reader.read)
      reader.close
      Process.wait(child)
      answer
    end
    Proven::Chance.listener = ->(_what, _place) {}
    begin
      ProvenDice.keep
      by_maker = forked.call do
        ProvenDice.keep
        Proven::Chance.forget
        ProvenDice.pair.each { |generator| ProvenDice.draw(generator) }
        # (EARLY was made before the doors were put up: nobody knows who made it.)
        [Proven::Chance.inherited, (ProvenDice.early; Proven::Chance.inherited)]
      end
      by_heir = forked.call do
        seen = [Proven::Chance.inherited]
        own = [Random.new(7), Random.new]
        Proven::Chance.forget
        own.each { |generator| ProvenDice.draw(generator) }
        seen << Proven::Chance.inherited # made by this very process: not handed down
        ProvenDice.pair.first.rand(10)
        seen << Proven::Chance.inherited # drawn by code that is not the app's: not on record
        ProvenDice.draw(ProvenDice.pair.first)
        seen << Proven::Chance.inherited
        ProvenDice.pick(ProvenDice.pair.last)
        seen << Proven::Chance.inherited # the first one stays
        # (further down, too)
        seen << forked.call { [Proven::Chance.inherited, (ProvenDice.draw(own.last); Proven::Chance.inherited)] }
      end
      by_list = forked.call { [ProvenDice.pick(ProvenDice.pair.last), Proven::Chance.inherited].last }
    ensure
      Proven::Chance.listener = nil
    end
    drew = ->(found, what) { found.is_a?(Array) && found.first == what && found.last.start_with?("#{dice}:") }
    check.call "물려받은 생성기(이 프로세스가 갈라져 나오기 전에 만들어진 것)에서 앱이 뽑은 것을 안다: 만든 프로세스에서는 아니고, 갈라져 나온 프로세스에서는 그렇다",
      by_maker[0].nil? && drew.call(by_maker[1], "Random#rand") && by_heir[0..2] == [nil, nil, nil] && drew.call(by_heir[3], "Random#rand") &&
      by_heir[4] == by_heir[3] && by_heir[5][0].nil? && drew.call(by_heir[5][1], "Random#rand") && drew.call(by_list, "sample")
    # 문은 Ruby의 메서드가 있던 자리에 선다(앞에 얹는 prepend가 아니다). 그 뒤에 다른 코드가 그 메서드에 별칭을 걸어 제 것을 이어 붙이거나
    # (alias_method 체인), 앞에 제 모듈을 얹거나, 메서드를 쥐어 가도 호출은 끝까지 가고, 뽑은 것은 들린다.
    # (되돌릴 수 없는 일이라 따로 띄운 프로세스에서 해 본다.)
    reader, writer = IO.pipe
    child = fork do
      reader.close
      # (gem이 하듯이: 앱의 것이 아닌 파일에서, 관습대로 지은 이름으로.)
      gem = "/gems/logged-draws-1.0/lib/logged_draws.rb"
      Random.singleton_class.class_eval(<<~CHAIN, gem, 1)
        alias_method :new_seed_without_log, :new_seed
        def new_seed = new_seed_without_log
      CHAIN
      Kernel.module_eval(<<~CHAIN, gem, 10)
        alias_method :rand_without_log, :rand
        def rand(*arguments) = rand_without_log(*arguments)
        private :rand, :rand_without_log
      CHAIN
      Array.class_eval(<<~CHAIN, gem, 20)
        def shuffle_with_log(*arguments, **options) = shuffle_without_log(*arguments, **options)
        alias_method :shuffle_without_log, :shuffle
        alias_method :shuffle, :shuffle_with_log
      CHAIN
      Array.prepend(Module.new { module_eval("def sample(*, **) = super", gem, 30) })
      held = Random.method(:rand)
      after = []
      Proven::Chance.listener = ->(what, place) { after << what if place.start_with?("#{dice}:") }
      answers = ProvenDice.chained << ProvenDice.held(held)
      writer.write(Marshal.dump([answers, after]))
      writer.close
      exit!(0)
    end
    writer.close
    answers, after = Marshal.load(reader.read)
    reader.close
    Process.wait(child)
    check.call "뽑는 문 뒤에 다른 코드가 별칭을 걸어 이어 붙이거나, 앞에 얹거나, 메서드를 쥐어 가도 호출은 끝까지 가고 뽑은 것은 들린다",
      answers == [0, Integer, 7, 7, 2, 0] && after == ["rand", "Random.new_seed", "sample", "shuffle", "Random.rand"] && Random.new_seed.is_a?(Integer)
    # 문이 선 자리의 주인, 누가 부를 수 있는가, 조상은 그대로다.
    check.call "뽑는 문은 메서드의 주인도, 조상도, 누가 부를 수 있는가도 바꾸지 않는다",
      Kernel.instance_method(:rand).owner == Kernel && Kernel.private_method_defined?(:rand) && Array.instance_method(:sample).owner == Array &&
      Random::Base.private_method_defined?(:initialize) && [Kernel, Array, Random, Random::Base].none? { |owner| owner.ancestors.any? { |one| one.name.to_s.start_with?("Proven") } } &&
      [Kernel, Random, SecureRandom].none? { |owner| owner.singleton_class.ancestors.any? { |one| one.name.to_s.start_with?("Proven") } } &&
      Random.method(:new_seed).arity.zero? && Random.new(1).method(:seed).arity.zero?
  ensure
    File.delete(dice) if File.exist?(dice)
  end

  begin
    load shapes.to_s
    plain = ProvenShapes.all
    Proven::Chance.install
    clock = Proven::Clock.new
    clock.set(Time.utc(2030, 1, 1))
    begin
      world = ProvenShapes.all
      own = [ProvenShapes::Stamp.now, ProvenShapes::Stamp.new, ProvenShapes::Custom.now, ProvenShapes::Custom.new, ProvenShapes::Custom.new(by: :me),
             ProvenShapes::Custom.new(in: "+09:00"), Time.new(precision: 3), ProvenShapes::Day.today, ProvenShapes::Moment.now]
      undisturbed = clock.disturbed.nil?
    ensure
      clock.release
    end
    after = ProvenShapes.all
    differing = plain.keys.reject { |name| plain[name] == world[name] && plain[name] == after[name] }
    check.call "세계 안에서도 시계·프로그램·무작위의 문은 앱에게 같은 모양으로 답한다(돌려주는 클래스, 부를 수 있는 이, 잘못 불렀을 때의 예외)#{" - 다른 것: #{differing.join(", ")}" if differing.any?}",
      differing.empty?
    check.call "Time·Date·DateTime을 상속한 앱의 클래스가 받는 지금 시각도 Proven의 시계의 것이다(제 initialize를 거쳐 만든 것도), 읽은 차례대로",
      own.all? { |time| time.year == 2030 } && own.first(6).each_cons(2).all? { |earlier, later| earlier < later } && undisturbed
    # 문을 블록으로 만든 메서드로 세우면 Ractor는 그 문을 부르지 못한다(Ractor::IsolationError). 문은 def로 세운다.
    Warning[:experimental] = false
    inside =
      begin
        Ractor.new { [Time.now.year, Time.new.year, Date.today.year, rand(3), Random.new(3).rand(5), [1, 2].sample, Process.clock_gettime(Process::CLOCK_REALTIME).class] }.take
      rescue Ractor::Error, StandardError => error
        error
      end
    check.call "문은 Ractor 안에서도 부를 수 있다(세계 밖에서는 Ruby가 하던 대로 답한다)#{" - #{inside.class}: #{inside.message[0, 120]}" if inside.is_a?(Exception)}",
      inside.is_a?(Array) && inside[0] == Time.now.year && inside[1] == Time.now.year && inside[2] == Date.today.year &&
      (0..2).cover?(inside[3]) && inside[4] == Random.new(3).rand(5) && [1, 2].include?(inside[5]) && inside[6] == Float
    check.call "세계가 끝나면 Time#initialize도 Ruby가 하던 대로 답한다(여전히 Time의 것이고, 밖에서 부를 수 없다)",
      Time.instance_method(:initialize).owner == Time && Time.private_method_defined?(:initialize) && ProvenShapes::Custom.new.year < 2030 &&
      Time.new(2031, 2, 3).month == 2
  ensure
    File.delete(shapes) if File.exist?(shapes)
  end

  unsupported = lambda do |name, statements|
    other, other_config = scratch(directory, name, statements)
    other.close
    begin
      Proven::Store::Sqlite.new(other_config, internal_tables: []).close
      false
    rescue Proven::Unsupported
      true
    end
  end
  check.call "트리거가 있으면 거부한다", unsupported.call("trigger", [
    %(CREATE TABLE "a" ("id" INTEGER PRIMARY KEY, "n" integer)),
    %(CREATE TRIGGER "bump" AFTER INSERT ON "a" BEGIN UPDATE "a" SET "n" = 1; END)
  ])
  check.call "WITHOUT ROWID 테이블은 거부한다", unsupported.call("without_rowid", [
    %(CREATE TABLE "a" ("code" varchar PRIMARY KEY, "n" integer) WITHOUT ROWID)
  ])
  memory = ActiveRecord::DatabaseConfigurations::HashConfig.new("test", "memory", { adapter: "sqlite3", database: ":memory:" })
  refused = begin
    Proven::Store::Sqlite.new(memory, internal_tables: [])
    false
  rescue Proven::Unsupported
    true
  end
  check.call "메모리 DB는 거부한다", refused
end

puts "#{checks} checks passed"
