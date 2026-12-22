# blob_text_proof.rb 와 같은 세계. 두 행동을 적은 순서만 바꿨다.
class BlobTextReorderedProof < Proven::Proof
  setup do
    Token.create!(label: "ci", digest: "abc")
  end

  action :rotate, digest: %w[abc xyz] do |digest:|
    Token.rotate!("ci", digest)
  end

  action :reissue, digest: %w[abc xyz] do |digest:|
    Token.find_by!(label: "ci").update!(digest: digest)
  end

  always "발급된 토큰은 언제나 자기 digest로 인증된다" do
    token = Token.find_by!(label: "ci")
    Token.authenticate(token.digest) == token
  end
end
