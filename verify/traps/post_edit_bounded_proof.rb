# post_edit_proof.rb에서 알려 준 대로, 올라가는 수에도 범위를 정했다.
class PostEditBoundedProof < Proven::Proof
  setup do
    Post.create!(title: "Hello")
  end

  action :retitle, post: Post, title: %w[Hello Goodbye] do |post:, title:|
    post.update!(title: title)
  end

  bound "두 번까지 고친다" do
    Post.maximum(:lock_version).to_i <= 2
  end

  always "두 번까지 고치는 동안, 글에는 제목이 있다" do
    Post.where(title: [nil, ""]).none?
  end
end
