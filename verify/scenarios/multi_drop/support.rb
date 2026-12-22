module ProofFactory
  def self.build(name, &body)
    Object.const_set(name, Class.new(Proven::Proof, &body))
  end
end
