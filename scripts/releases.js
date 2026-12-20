'use strict';
// NightWatch's signed releases.json: write it, check it, compare versions. Used by scripts/release.sh and scripts/publish.sh.
//   releases.json = { payload: "<JSON text>", signature: "<base64 Ed25519 of payload>" }
//   payload       = { product, image, latest, published, files: { name: sha256 }, versions: [{ version, date, security, notes: [] }] }
// The format must not change: installed apps check it with the same public key (SentriXaBackend server/src/releases.js, which
// this is ported from), and so does get.sentrixa.fr's server (linexa-infra, linexa-signed-pull) before it publishes anything.
//
//   node scripts/releases.js sign --dir DIR --version X.Y.Z --image REPO [--security] [--notes "…"]…
//        signs DIR/releases.json with the private key (SENTRIXA_KEY, default ~/.sentrixa/release.key), which must match
//        release-key.pem. The versions published before are kept, from DIR/releases.json (checked first).
//   node scripts/releases.js verify [--dir DIR] [--key PEM]
//        releases.json signed by PEM (default release-key.pem), for nightwatch, every file it lists there and as signed;
//        prints the version. Exit 1 and the reason otherwise.
//   node scripts/releases.js cmp A B      prints 1, 0 or -1 (A newer, the same, older)
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');

const PRODUCT = 'nightwatch';
const VERSION = /^\d+\.\d+\.\d+$/;
const ROOT = path.join(__dirname, '..');
const PUBLIC_KEY = path.join(ROOT, 'release-key.pem');
// what a release is: the files get.sentrixa.fr serves, besides releases.json (linexa-infra's site.files lists the same names)
const FILES = ['SHA256SUMS', 'VERSION', 'docker-compose.yml', 'install.sh', 'nightwatch'];

// 1.10.0 > 1.9.3; only x.y.z
function cmp(a, b) {
  const x = String(a).split('.').map(Number), y = String(b).split('.').map(Number);
  for (let i = 0; i < 3; i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) - (y[i] || 0);
  return 0;
}

function sign(payload, privateKeyPem) {
  const text = JSON.stringify(payload);
  return { payload: text, signature: crypto.sign(null, Buffer.from(text), privateKeyPem).toString('base64') };
}

// -> the payload, checked; throws when it is not signed by the key or not well formed
function verify(doc, key) {
  if (!doc || typeof doc.payload !== 'string' || typeof doc.signature !== 'string') throw new Error('not a releases file');
  if (!crypto.verify(null, Buffer.from(doc.payload), key, Buffer.from(doc.signature, 'base64'))) throw new Error('bad signature: not signed by our release key');
  const p = JSON.parse(doc.payload);
  if (p.product !== PRODUCT || !VERSION.test(p.latest || '') || !Array.isArray(p.versions)) throw new Error('not a releases file for this product');
  for (const v of p.versions) if (!VERSION.test(v.version || '')) throw new Error(`bad version in the releases file: ${v.version}`);
  return p;
}

const sha256 = (file) => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

function opts(argv) {
  const o = { notes: [], security: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--security') o.security = true;
    else if (a === '--notes') o.notes.push(argv[++i]);
    else if (a.startsWith('--')) o[a.slice(2)] = argv[++i];
    else (o._ = o._ || []).push(a);
  }
  return o;
}

function cmdSign(o) {
  if (!o.dir || !VERSION.test(o.version || '') || !o.image) throw new Error('usage: sign --dir DIR --version X.Y.Z --image REPO [--notes …] [--security]');
  const keyFile = process.env.SENTRIXA_KEY || path.join(os.homedir(), '.sentrixa', 'release.key');
  if (!fs.existsSync(keyFile)) throw new Error(`no signing key at ${keyFile}: node scripts/release-key.js (once)`);
  const key = fs.readFileSync(keyFile, 'utf8');
  const pub = crypto.createPublicKey(key).export({ type: 'spki', format: 'pem' });
  if (pub.trim() !== fs.readFileSync(PUBLIC_KEY, 'utf8').trim()) throw new Error(`${keyFile} does not match release-key.pem`);

  // the versions published before: kept, but only from a releases.json signed by our key. One that is not (a new key) is
  // refused rather than silently dropped, unless NIGHTWATCH_NEW_HISTORY=1 says to start the list again.
  let versions = [];
  const local = path.join(o.dir, 'releases.json');
  if (fs.existsSync(local)) {
    try { versions = verify(readJson(local), pub).versions; } catch (e) {
      if (!process.env.NIGHTWATCH_NEW_HISTORY) throw new Error(`the releases published before can't be read (${e.message}): NIGHTWATCH_NEW_HISTORY=1 starts the list again`);
      console.warn(`  ! the releases published before can't be read (${e.message}): the list starts again`);
    }
  }
  if (versions.some((v) => cmp(v.version, o.version) >= 0)) throw new Error(`${o.version} is not newer than what is published (${versions[0].version})`);

  const files = {};
  for (const f of FILES) {
    const file = path.join(o.dir, f);
    if (!fs.existsSync(file)) throw new Error(`${f} is missing from ${o.dir}`);
    files[f] = sha256(file);
  }
  const date = new Date().toISOString();
  versions = [{ version: o.version, date, security: o.security, notes: o.notes.filter(Boolean) }, ...versions].slice(0, 30);
  const payload = { product: PRODUCT, image: o.image, latest: o.version, published: date, files, versions };
  fs.writeFileSync(local, JSON.stringify(sign(payload, key), null, 1) + '\n');
  console.log(`  ✓ releases.json signed: ${o.version}${o.security ? ' (security fix)' : ''}, ${versions.length} version(s) listed`);
}

// the checks get.sentrixa.fr's server makes before it publishes: signature, product, every listed file as signed, and the
// files of a release all listed. Prints "VERSION IMAGE".
function cmdVerify(o) {
  const dir = o.dir || ROOT;
  const p = verify(readJson(path.join(dir, 'releases.json')), fs.readFileSync(o.key || PUBLIC_KEY, 'utf8'));
  const files = p.files || {};
  for (const f of FILES) if (!(f in files)) throw new Error(`${f} is not in the signed release`);
  for (const [f, want] of Object.entries(files)) {
    if (!/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(f) || f === 'releases.json') throw new Error(`a bad file name: ${f}`);
    const file = path.join(dir, f);
    if (!fs.existsSync(file) || !fs.lstatSync(file).isFile()) throw new Error(`${f} is missing`);
    if (sha256(file) !== want) throw new Error(`${f} does not match the signed release`);
  }
  console.log(`${p.latest} ${p.image}`);
}

function main(argv) {
  const [cmd, ...rest] = argv;
  if (cmd === 'sign') return cmdSign(opts(rest));
  if (cmd === 'verify') return cmdVerify(opts(rest));
  if (cmd === 'cmp') {
    const [a, b] = rest;
    if (!VERSION.test(a || '') || !VERSION.test(b || '')) throw new Error('usage: cmp X.Y.Z X.Y.Z');
    return console.log(Math.sign(cmp(a, b)));
  }
  throw new Error('usage: node scripts/releases.js sign … | verify [--dir DIR] [--key PEM] | cmp A B');
}

module.exports = { cmp, sign, verify, FILES, PRODUCT, VERSION };

if (require.main === module) {
  try { main(process.argv.slice(2)); } catch (e) { console.error(`  ✗ ${e.message}`); process.exit(1); }
}
