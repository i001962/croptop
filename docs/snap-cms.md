# Snap CMS experiment

Branch: `snap-cms` in i001962/croptop and i001962/SiteTemplateCroptop.
Started 2026-12-19. Experiment, not upstream Croptop direction.

## Idea

Croptop is the CMS, Hypersnap is the state, Hyperpass is the login,
a snap is a post that runs.

- IPNS site tied to a FID: the publication, author identity built in.
- Planet folders/posts: the filing system.
- Snap folder in the planet: program (bytecode + manifest +
  presentation), pinned by CID. Content addressing solves bytecode
  availability; the CMS is the registry.
- Post referencing that folder: instance = program CID + config hash
  + author FID, computable before posting. Site post, cast, quote
  all point at the same instance and state.
- One runtime extension in post-footer runs every snap. Snaps are
  content, not code installs. Reader approves the runtime once.
- Hyperpass scoped signer: reader login. Actions are signed casts /
  finite calls. State replays on Hypersnap (Path B today, FIP-21
  Snap Compute if it lands).
- Cast embedding the instance: distribution and signed share.

## Levels

- Template/host: frame, slots, sandbox, identity chip, dialog,
  account sharing. Auth lives here, up a level from extensions.
- Hyperpass: passkey, signer vault, scopes, consent.
- Extensions: comments, snap runtime. Consume
  identity.current/connect/approve, never hold keys.
- Theme: look only (colors, font, background). Safe shareable data.
  May style the snap card, nothing more.

Shared account is not shared permission: connect once at site
level, scopes stay per extension/app.

## Settled cuts (2026-12-19)

- Subscribe = follow-author via Hyperpass, author FID in extension
  config. Already covered, not a separate extension.
- Search = theme searching the planet, not an extension.
- Money = Croptop theme + Juicebox, Jango's lane.
- Signed share = interesting, falls out of instance embedding.
- No token-gated posts: planet.json is public, gating is theater
  unless content ships encrypted.

## Known gap

Public template source lags the shipped binary: build ~598-599 in
Planetable/SiteTemplateCroptop, no extension or identity-bridge
code, while Croptop 0.13.57 ships template 624. Forking the public
repo does not get the current template. Options: Jango pushes
current template source, or reconstruct from shipped site output
(live planet sites carry the rendered template JS) as reference.

Extension context today: siteId, ipns, postId, settings, origins,
plus storage/identity/autoResize APIs. No post title/tags/body, no
articles index. Content-aware extensions fetch planet.json via a
declared origin and an owner-filled Site URL field.

## Open questions

- Where snaps live: post folder, extension package, or planet
  top-level `snaps/`? Post folder is the leading candidate.
- Instance config format and canonical hashing.
- VM inside extension sandbox: interpreter size, catalog UI limits.
- State write path pre-FIP: Path B cast replay + indexer.
