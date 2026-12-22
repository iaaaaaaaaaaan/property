Property.configure do |property|
  property.actors { User.where(name: ENV.fetch("ACTORS", "David,JZ,Kevin").split(",")).order(:name) }
  property.label(&:name)
  property.sign_in { |session, user| session.post "/session", params: { email_address: user.email_address, password: "secret123456" } }

  # Room::MessagesCount keeps this true with triggers, for every way of writing.
  property.always("rooms.messages_count is the number of messages in the room") do
    Room.where("messages_count != (select count(*) from messages where messages.room_id = rooms.id)").none?
  end

  # Rooms::Direct: "a single set of users will always refer to the same direct room". Room#destroy_later empties a room first.
  property.always("one set of people has at most one direct room") do
    sets = Rooms::Direct.all.map { |room| room.memberships.pluck(:user_id).sort }.reject(&:empty?)
    sets.uniq.size == sets.size
  end

  # Room#direct_rooms_keep_their_type. The first call, on the fixtures, remembers which rooms were direct.
  direct_room_ids = nil
  property.always("a direct room never becomes another kind of room") do
    direct_room_ids ||= Room.directs.ids
    Room.where(id: direct_room_ids).without_directs.none?
  end

  # Session#user_can_still_sign_in: "A password change, a ban or a deactivation ends every session".
  property.always("banned and deactivated users have no sessions") do
    Session.joins(:user).merge(User.where.not(status: :active)).none?
  end

  # Message::Searchable removes a message from the index when it is destroyed.
  property.always("the search index has no rows for deleted messages") do
    ActiveRecord::Base.connection.select_value("select count(*) from message_search_index where rowid not in (select id from messages)").zero?
  end
end
