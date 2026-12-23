# tag_proof.rb와 같은 세계. 태그를 바꿀 때마다 새 행(새 id)이 생기므로, 몇 번까지 바꿔 볼지를 증명이 직접 센다.
class TagBoundedProof < Proven::Proof
  setup do
    @post = Post.create!(title: "Hello")
    @retags = 0
  end

  action :retag, names: [%w[ruby], %w[ruby rails], []] do |names:|
    @retags += 1
    @post.retag!(names)
    assert_equal names.sort, @post.tags.order(:name).pluck(:name)
  end

  bound "태그는 두 번까지 바꿔 본다" do
    @retags <= 2
  end

  always "두 번까지 바꾸는 동안, 같은 이름의 태그는 하나뿐이다" do
    Tag.group(:name).having("COUNT(*) > 1").none?
  end
end
