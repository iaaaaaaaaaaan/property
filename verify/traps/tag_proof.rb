# 태그 바꾸기: insert_all로 한꺼번에 넣는다. 같은 이름의 태그는 하나뿐이어야 한다.
# insert_all은 created_at·updated_at을 데이터베이스의 시계로 채운다. Proven의 시계가 아니라서 판정할 수 없다:
# 무엇 때문이고 어떻게 고치면 되는지를 알려 줘야 한다.
class TagProof < Proven::Proof
  setup do
    @post = Post.create!(title: "Hello")
  end

  action :retag, names: [%w[ruby], %w[ruby rails], []] do |names:|
    @post.retag!(names)
    assert_equal names.sort, @post.tags.order(:name).pluck(:name)
  end

  always "같은 이름의 태그는 하나뿐이다" do
    Tag.group(:name).having("COUNT(*) > 1").none?
  end
end
