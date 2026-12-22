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

  store.close
  app.close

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
