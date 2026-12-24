# 두 번째 판의 증명이 쓰는 시작 상태(settle_room)가 앱의 길이 만드는 행과 같은가. 시각은 뺀다. Proven의 코드는 쓰지 않는다.
require_relative "support"
module CampfireWorld; end
load File.expand_path("../proofs/second/settled_world.rb", __dir__)
R = Reenact
include SettledWorld
def rows = [ Room.order(:id).map { it.attributes.except("created_at", "updated_at") }, Membership.order(:id).map { it.attributes.except("created_at", "updated_at") } ]
results = [ true, false ].map do |by_app|
  R.empty!
  R.account
  a, b, c = R.user("admin", role: :administrator), R.user("jz"), R.user("kevin")
  if by_app
    Rooms::Open.create!(name: "All Talk", creator: a)
    Rooms::Closed.create_for({ name: "Designers", creator: b }, users: [ b, c ])
    Rooms::Direct.create_for({ creator: a }, users: [ a, b ])
  else
    settle_room "Rooms::Open", name: "All Talk", creator: a, users: [ a, b, c ]
    settle_room "Rooms::Closed", name: "Designers", creator: b, users: [ b, c ]
    settle_room "Rooms::Direct", creator: a, users: [ a, b ]
  end
  rows
end
puts results.first == results.last ? "같다: #{results.first.map(&:size).inspect}행(rooms, memberships)" : "다르다:\n#{results.map(&:inspect).join("\n")}"
