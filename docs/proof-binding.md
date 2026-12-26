# Proof binding MVP

planet.json `proofBinding`: v, ipns, sitePub, owner, chainId, issuedAt, expiresAt, nonce, scope, signerPub, signerExpiresAt, revocation, proof (EIP-712), siteProof (Ed25519).
Badge: Owned by 0x… · k51… · proof valid/revoked · publish signer expires …
Scoped publish signer: generate locally, grant request via generic pairing consent, expiry/renew/revoke states in Croptop, full site key fallback Advanced only.
Blockers: host/resolver proof+revocation verification, IPNS delegate record, ML-DSA co-sign binding.
