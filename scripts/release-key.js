'use strict';
// Makes the release signing key, once: the private key in ~/.sentrixa/release.key (600, never in a repo; back it up somewhere
// safe: losing it means installs can no longer trust new releases), the public key in release-key.pem (committed).
// Refuses to replace an existing private key.   node scripts/release-key.js
// SENTRIXA_KEY_DIR puts the private key elsewhere (a rehearsal's throwaway key).
//
// A new key must be trusted everywhere the old one was, or every release signed with it is refused:
//   - every released nightwatch command carries the key (scripts/release.sh writes it in): installs trust the key of the
//     command they run, so the first release carrying a new key must be signed with the old one (not supported by
//     scripts/release.sh yet: plan it);
//   - linexa-infra site.pull.key: the key get.sentrixa.fr's server checks releases.json with before it publishes.
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const dir = process.env.SENTRIXA_KEY_DIR || path.join(os.homedir(), '.sentrixa');
const priv = path.join(dir, 'release.key');
const pub = path.join(__dirname, '..', 'release-key.pem');
if (fs.existsSync(priv)) { console.error(`${priv} exists already: not replaced`); process.exit(1); }
const { publicKey, privateKey } = crypto.generateKeyPairSync('ed25519');
fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
fs.writeFileSync(priv, privateKey.export({ type: 'pkcs8', format: 'pem' }), { mode: 0o600 });
fs.writeFileSync(pub, publicKey.export({ type: 'spki', format: 'pem' }));
console.log(`private key: ${priv} (keep it safe, never share it)
public key:  ${pub} (commit it)
Then trust it where the old one was: a release carrying it, signed with the old key; linexa-infra site.pull.key.`);
