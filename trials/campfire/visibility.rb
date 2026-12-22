# Who may see a record. Only property.rb copies from run 7 on know `visible`.
Property.configure do |property|
  member = ->(user, room) { Membership.exists?(user_id: user.id, room_id: room.id) }

  property.visible(Room)        { |user, room| member.(user, room) }
  property.visible(Membership)  { |user, membership| member.(user, membership.room) }
  property.visible(Message)     { |user, message| member.(user, message.room) }
  property.visible(Boost)       { |user, boost| member.(user, boost.message.room) }
  property.visible(User)        { true }
  property.visible(CustomEmoji) { true }
end
