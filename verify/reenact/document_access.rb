# Proven을 쓰지 않고, 앱에 실제 HTTP 요청을 보내 반례의 걸음을 그대로 밟는다.
require "json"

trace = JSON.parse(File.read(ARGV.fetch(0)))
property = ARGV.fetch(1)
abort "DB가 비어 있지 않습니다" unless [ User, Document ].all? { |model| model.count.zero? }

owner = User.create!(name: "owner")
User.create!(name: "stranger")
User.create!(name: "admin", admin: true)
Document.create!(owner: owner, title: "Diary", body: "secret", confidential: true)
Document.create!(owner: owner, title: "Flyer", body: "hello", confidential: false)

may_read = ->(user, document) { user.admin? || user.id == document.owner_id || !document.confidential? }
browser = ActionDispatch::Integration::Session.new(Rails.application) # 쿠키는 걸음에서 걸음으로 이어진다
violated = false

trace.fetch("recipe").each do |step|
  arguments = step.fetch("args")
  user = User.find(arguments.fetch(step["action"] == "set_confidential" ? "editor" : "reader").fetch("id"))
  browser.post "/session", params: { name: user.name }
  abort "로그인 실패" unless browser.response.status == 204

  violated ||=
    case step.fetch("action")
    when "read"
      document = Document.find(arguments.fetch("document").fetch("id"))
      browser.get "/documents/#{document.id}"
      may_read.call(user, document) ? browser.response.status != 200 : browser.response.status != 404
    when "list"
      browser.get "/documents"
      expected = Document.order(:id).select { |document| may_read.call(user, document) }.map(&:title)
      JSON.parse(browser.response.body).map { |document| document["title"] } != expected
    when "set_confidential"
      document = Document.find(arguments.fetch("document").fetch("id"))
      wanted = arguments.fetch("confidential")
      browser.patch "/documents/#{document.id}", params: { document: { confidential: wanted } }
      now = Document.find(document.id).confidential
      if user.admin? || user.id == document.owner_id
        browser.response.status != 200 || now != wanted
      else
        ![ 403, 404 ].include?(browser.response.status) || now != document.confidential
      end
    else abort "모르는 행동: #{step["action"]}"
    end
end

abort "모르는 성질: #{property}" unless property.start_with?("행동 ")
puts JSON.generate(violated: violated)
