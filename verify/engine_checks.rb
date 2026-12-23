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
        program && program.first.start_with?("#{doors}:") && program.last == words && returned == value
      }
    check.call "앱 밖의 코드가 실행한 프로그램은 적지 않는다",
      through.call(-> { system("true") }) == [nil, true] && through.call(-> { Open3.capture2("echo", "hi").first }) == [nil, "hi\n"]
    check.call "시계를 거두면 그 문들은 원래대로다",
      Kernel.instance_method(:system).source_location.nil? && Kernel.instance_method(:`).source_location.nil? &&
      Process.method(:spawn).source_location.nil? && IO.method(:popen).source_location.nil? &&
      !Kernel.private_method_defined?(:__proven_real_system) && !Object.new.respond_to?(:system)
  ensure
    File.delete(doors) if File.exist?(doors)
  end

  # 앱이 부팅하는 동안과 증명 파일을 읽는 동안에는 시계의 문에 듣는 메서드가 걸려 있다(Clock.overhear). 그때 문을 쥔 것은
  # (Time.method(:now)를 상수에 담기, alias, 그 위에 제 메서드를 얹기 - Timecop이 읽힐 때 그렇게 한다) 그 뒤에도 답해야 하고,
  # 세계 안에서는 그 세계의 시계로 답해야 하며, 얹은 것은 치우면 안 된다.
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
    check.call "듣기가 끝나면 문은 원래대로다",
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
      unheeded = Time.now.year == 2030
      stopped = nil
      settled = clock.disturbed.nil?
    ensure
      clock.release
    end
    check.call "그 도구를 읽어 둔 앱에서도 세계의 시계는 Proven의 것이고, 그 도구가 시간을 멈추면 알아챈다",
      ours && moved == :moved && unheeded && settled

    # 세계가 시작되기 전에 쥐어 둔 다른 문들은 원래 메서드다(그 문들은 세계가 시작될 때 걸린다). 하던 대로 동작해야 한다.
    # Proven은 그것으로 한 일을 듣지 못한다: 알려진 한계이고, 여기 적어 둔 대로다.
    before = {
      gettime: Process.method(:clock_gettime), mtime: File.method(:mtime), sleep: method(:sleep), rand: Random.method(:rand),
      system: method(:system)
    }
    clock = Proven::Clock.new
    clock.set(Time.utc(2030, 1, 1))
    begin
      as_ever = before[:gettime].call(Process::CLOCK_REALTIME) < Time.utc(2029, 1, 1).to_f && before[:mtime].call(__FILE__).year < 2030 &&
                before[:sleep].call(0).zero? && (0...3).cover?(before[:rand].call(3)) && before[:system].call("true") == true
      unheard = clock.wall.nil? && clock.program.nil?
    ensure
      clock.release
    end
    check.call "세계가 시작되기 전에 쥐어 둔 다른 문들(Process.clock_gettime, File.mtime, sleep, rand, system)은 하던 대로 동작한다(듣지는 못한다)",
      as_ever && unheard
  ensure
    Time.singleton_class.send(:alias_method, :now, :proven_check_untouched)
    %i[proven_check_untouched proven_check_alias proven_check_under].each do |name|
      Time.singleton_class.send(:remove_method, name) if Time.singleton_class.method_defined?(name)
    end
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
