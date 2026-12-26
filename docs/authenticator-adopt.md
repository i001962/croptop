# Authenticator adopt experiment

Goal: add an existing Croptop site to desktop without showing, downloading,
or pasting a PEM.

## User flow

1. Croptop: Your sites -> + -> Add existing site.
2. One primary button: Continue with Hyperpass.
3. Browser opens Hyperpass. Passkey. Choose site.
4. Plain consent: Give this Croptop install control of <site>?
5. Croptop shows Waiting, then Fetching site, then Done.
6. Site opens ready to edit. Publish stays explicit.

Manual PEM adopt remains a quiet fallback under Advanced.

## Protocol

Generic authenticator handoff, not Hyperpass-specific.

1. Croptop creates a single-use session: random code, expiry under five
   minutes, ephemeral X25519 keypair, device label.
2. Croptop opens the authenticator with the code and ephemeral public key
   in the URL fragment. Fragment data is not sent to the authenticator server.
3. Authenticator unlocks with passkey, lets the user choose a site, and
   shows the exact site address and receiving device.
4. Authenticator encrypts `{name, pem}` to the ephemeral public key using
   X25519 + HKDF-SHA256 + AES-256-GCM. Associated data binds protocol
   version, session code, site address, and expiry.
5. Ciphertext returns through a pairing relay or localhost callback.
   Relay sees ciphertext and routing metadata only.
6. Croptop decrypts once, verifies the key derives the claimed k51 name,
   adopts, syncs published content and template, deletes session secrets,
   and reports Done. PEM is never displayed or logged.

## Changes needed

Croptop:
- Add existing site primary flow in macOS and web console.
- Session start/status/complete endpoints in local server.
- X25519 decrypt, expiry, replay and origin checks.
- Waiting/fetching/done/error states; cancel and retry.
- Store received key in existing keystore, ideally macOS Keychain.
- Preserve template/settings during adopt and first publish.

Hyperpass:
- Adopt consent screen and site picker.
- Release encrypted site key only after passkey unlock and explicit consent.
- Pairing relay endpoint for ciphertext, or localhost callback support.
- Audit log entry: site, device label, time, revoke guidance.

## Security notes

- This transfers full site control. Consent copy must say so plainly.
- Short expiry, single use, session binding, and device label are required.
- A scoped publish signer would be safer long term, but needs IPNS and
  ML-DSA co-signing support in desktop publish. Encrypted key handoff is
  the smooth v1.
- Hyperpass convenience trust remains: hosted origin code delivery and
  passkey provider sync. Self-hosted authenticator origin should work.

## My sites and Pako model

My sites is a local library: site records, drafts, attachments, template,
and settings. Loading and editing a site does not need its PEM. The key is
needed only to sign a new IPNS record when publishing.

Smooth target:

- A verified Hyperpass site stays in My sites permanently.
- Drafts work offline with no passkey prompt.
- Publish asks Hyperpass/Pako for a scoped publish approval.
- Approval can last for one publish or a short session.
- Desktop never stores a plaintext PEM for a Hyperpass-linked site.
- Revoke in Hyperpass stops future publishing from that install.

Croptop creates a site key automatically today for a new local site. That
key should be sealed into a Pako app-key bundle extension at creation, with
Hyperpass unlock, recovery, export, and revoke. Existing local PEMs can be
imported into Pako once, verified against the site k51, then removed from
plaintext local storage by explicit user choice.

Implementation shape: replace direct keystore signing in publish with a
Signer interface. LocalSigner covers today's PEM. PakoSigner requests a
scoped signature or one-session encrypted key release from Hyperpass.
IPNS signing and ML-DSA co-signing must both be covered before claiming
no local PEM.
