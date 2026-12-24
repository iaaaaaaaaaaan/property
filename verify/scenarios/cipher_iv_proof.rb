# 암호 라이브러리가 뽑는 값(OpenSSL::Cipher#random_iv - Active Record 암호화가 암호문마다 뽑는 IV)이 행에 남는 세계.
# 그 바이트도 OpenSSL::Random이 내주는 것이라서, opaque_tokens를 적으면 걸음과 함께 적어 두었다가 다시 준다.
class CipherIvProof < Proven::Proof
  opaque_tokens

  action(:seal) do
    cipher = OpenSSL::Cipher.new("aes-256-gcm").encrypt
    User.create!(name: cipher.random_iv.unpack1("H*"))
  end

  bound("사용자는 2명까지") { User.count <= 2 }

  always("이름이 있다") { User.where(name: nil).none? }
end
