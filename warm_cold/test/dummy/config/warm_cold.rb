WarmCold.next_viewer do |session|
  session.post "/session", params: { user_id: User.create!(name: "Next viewer").id }
end
