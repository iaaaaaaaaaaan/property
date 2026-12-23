# variant_proof.rb에서 setup의 Time.current 한 줄만 뺐다. 같은 세계, 같은 성질이다.
class VariantOtherParityProof < Proven::Proof
  setup do
    @owner = User.create!(name: "owner")
  end

  action :write do
    Document.create!(owner: @owner, title: "Diary", body: "new") unless Document.exists?
  end

  always "시계를 한 번 덜 읽어도, 문서는 언제나 A안에 배정된다" do
    Document.all.all? { |document| document.variant == "A" }
  end
end
