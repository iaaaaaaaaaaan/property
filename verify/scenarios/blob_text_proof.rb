# TEXT 'abc' 와 BLOB x'616263' 은 SQLite에서 서로 다른 값이다(비교하면 같지 않다).
# Proven은 두 값을 같은 상태로 본다.
#
# Token.rotate! 은 update_all(["digest = ?", digest]) 로 쓴다 → binary 열에 TEXT 가 들어간다.
# Token#update!(digest:) 는 BLOB 으로 쓴다. Token.authenticate 는 BLOB 으로 찾는다.
class BlobTextProof < Proven::Proof
  setup do
    Token.create!(label: "ci", digest: "abc")
  end

  action :reissue, digest: %w[abc xyz] do |digest:|
    Token.find_by!(label: "ci").update!(digest: digest)
  end

  action :rotate, digest: %w[abc xyz] do |digest:|
    Token.rotate!("ci", digest)
  end

  always "발급된 토큰은 언제나 자기 digest로 인증된다" do
    token = Token.find_by!(label: "ci")
    Token.authenticate(token.digest) == token
  end
end
