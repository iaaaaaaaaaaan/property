require_relative "../fizzy_world"

# 카드에 그림 하나를 붙인다. Active Storage의 이벤트가 나고, 이 앱은 Rails의 로그 구독자에 자기 메서드를 얹어 두었다
# (lib/rails_ext/active_storage_log_subscriber_filtered_urls.rb).
class MinAttachmentProof < Proven::Proof
  include FizzyWorld
  opaque_tokens

  setup do
    account, @owner = create_account
    acting_as(@owner) { create_card(Board.create!(name: "Home", creator: @owner), "Card", creator: @owner) }
  end

  action(:attach, card: Card) do |card:|
    acting_as(@owner) { card.image.attach(io: StringIO.new("hello"), filename: "hello.txt", content_type: "text/plain") }
  end

  bound("파일은 하나까지") { ActiveStorage::Attachment.count <= 1 }

  always("붙인 파일의 크기는 장부에 적혀 있다") { Storage::Entry.where.not(board_id: nil).sum(:delta) == ActiveStorage::Attachment.where(name: "image").joins(:blob).sum(:byte_size) }
end
