# 글 고치기: 글에는 lock_version 열이 있어서(낙관적 잠금) 고칠 때마다 1씩 올라간다.
# 제목이 두 가지뿐이어도 세계는 끝나지 않는다. 무엇이 계속 달라지는지와 범위를 정하는 법을 알려 줘야 한다.
class PostEditProof < Proven::Proof
  setup do
    Post.create!(title: "Hello")
  end

  action :retitle, post: Post, title: %w[Hello Goodbye] do |post:, title:|
    post.update!(title: title)
  end

  always "글에는 제목이 있다" do
    Post.where(title: [nil, ""]).none?
  end
end
