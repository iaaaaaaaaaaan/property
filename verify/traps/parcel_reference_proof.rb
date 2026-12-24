# 소포의 번호는 uuid_v7의 앞 열두 자리(밀리초)다. 같은 밀리초에 접수한 둘은 한 소포가 되고, 1밀리초라도 떨어지면 두 소포가 된다:
# 두 성질 모두 걸음이 얼마나 빨리 이어지느냐에 달려 있어서, 어느 쪽도 증명도 반례도 아니다.
class ParcelReferenceProof < Proven::Proof
  opaque_tokens

  action(:register) do
    Parcel.register!
    @asked = @asked.to_i + 1
  end

  bound("세 번까지") { @asked.to_i <= 3 }

  always("소포는 하나뿐이다") { Parcel.count <= 1 }
  always("소포는 접수한 만큼 있다") { Parcel.count == @asked.to_i }
end
