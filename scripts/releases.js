'use strict';
// NightWatch's signed releases.json: write it, check it, compare versions; the signing key. Used by scripts/release.sh.
//   releases.json = { payload: "<JSON text>", signature: "<base64 Ed25519 of payload>" }
//   payload       = { product, image, latest, release, published, files: { name: sha256 }, versions: [{ version, date, security, notes: [] }] }
//   release       = the number of this release of these files (VERSION), and versions: those before it. Not the app's.
//   latest        = the app's newest version when it was signed: what commands up to 0.4.1 update to (later ones ask the registry)
// The format must not change: installs check it with the key their nightwatch command carries (nightwatch, read_release),
// commands up to 0.4.1 through the app (SentriXaBackend server/src/releases.js until 7d9283e, which this is ported from), and
// get.sentrixa.fr's server (linexa-infra, linexa-signed-pull) checks it before it publishes anything.
//
//   node scripts/releases.js sign --dir DIR --version X.Y.Z --app X.Y.Z --image REPO
//        signs DIR/releases.json with the private key (SENTRIXA_KEY, default ~/.sentrixa/release.key), which must match
//        release-key.pem. The versions published before are kept, from DIR/releases.json (checked first).
//   node scripts/releases.js verify [--dir DIR] [--key PEM]
//        releases.json signed by PEM (default release-key.pem), for nightwatch, every file it lists there and as signed;
//        prints the release, the image and the app's version. Exit 1 and the reason otherwise.
//   node scripts/releases.js cmp A B      prints 1, 0 or -1 (A newer, the same, older)
//   node scripts/releases.js embed-key FILE [--key PEM]   writes PEM (default release-key.pem) into the nightwatch command FILE,
//        between its "# release-key begin" and "# release-key end" lines: the key it checks releases.json with
//   node scripts/releases.js embedded-key FILE           prints the key FILE trusts
//   node scripts/releases.js keygen      the signing key, once (scripts/release.sh key)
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
  if (p.release === undefined) p.release = p.latest;   // up to 0.4.1, one number for both
  if (!VERSION.test(p.release)) throw new Error('no release number in the releases file');
  for (const v of p.versions) if (!VERSION.test(v.version || '')) throw new Error(`bad version in the releases file: ${v.version}`);
  return p;
}

const sha256 = (file) => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

function opts(argv) {
  const o = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) o[a.slice(2)] = argv[++i];
    else (o._ = o._ || []).push(a);
  }
  return o;
}

function cmdSign(o) {
  if (!o.dir || !VERSION.test(o.version || '') || !VERSION.test(o.app || '') || !o.image) throw new Error('usage: sign --dir DIR --version X.Y.Z --app X.Y.Z --image REPO');
  const keyFile = process.env.SENTRIXA_KEY || path.join(os.homedir(), '.sentrixa', 'release.key');
  if (!fs.existsSync(keyFile)) throw new Error(`no signing key at ${keyFile}: scripts/release.sh key (once)`);
  const key = fs.readFileSync(keyFile, 'utf8');
  const pub = crypto.createPublicKey(key).export({ type: 'spki', format: 'pem' });
  if (pub.trim() !== fs.readFileSync(PUBLIC_KEY, 'utf8').trim()) throw new Error(`${keyFile} does not match release-key.pem`);

  // the versions published before: kept, but only from a releases.json signed by our key. One that is not (a new key) is
  // refused rather than silently dropped, unless NIGHTWATCH_NEW_HISTORY=1 says to start the list again.
  let versions = [], before = null;
  const local = path.join(o.dir, 'releases.json');
  if (fs.existsSync(local)) {
    try { before = verify(readJson(local), pub); versions = before.versions; } catch (e) {
      if (!process.env.NIGHTWATCH_NEW_HISTORY) throw new Error(`the releases published before can't be read (${e.message}): NIGHTWATCH_NEW_HISTORY=1 starts the list again`);
      if (process.env.NIGHTWATCH_NEW_HISTORY !== "quiet") console.warn(`  ! the releases published before can't be read (${e.message}): the list starts again`);
    }
  }
  if (versions.some((v) => cmp(v.version, o.version) >= 0)) throw new Error(`${o.version} is not newer than what is published (${versions[0].version})`);

  // get.sentrixa.fr's server refuses one whose latest goes back
  if (before && cmp(before.latest, o.app) > 0) throw new Error(`the app's ${o.app} is older than the ${before.latest} published before`);

  const files = {};
  for (const f of FILES) {
    const file = path.join(o.dir, f);
    if (!fs.existsSync(file)) throw new Error(`${f} is missing from ${o.dir}`);
    files[f] = sha256(file);
  }
  const date = new Date().toISOString();
  versions = [{ version: o.version, date, security: false, notes: [] }, ...versions].slice(0, 30);
  const payload = { product: PRODUCT, image: o.image, latest: o.app, release: o.version, published: date, files, versions };
  fs.writeFileSync(local, JSON.stringify(sign(payload, key), null, 1) + '\n');
  console.log(`  ✓ releases.json signed: ${o.version}, ${versions.length} release(s) listed`);
}

// the checks get.sentrixa.fr's server makes before it publishes: signature, product, every listed file as signed, and the
// files of a release all listed. Prints "RELEASE IMAGE APP".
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
  console.log(`${p.release} ${p.image} ${p.latest}`);
}

// the public key the nightwatch command trusts, between its "# release-key begin" and "# release-key end" lines
const KEY_BLOCK = /(# release-key begin\n)RELEASE_KEY='([^']*)'(\n# release-key end)/;
function embeddedKey(file) {
  const m = KEY_BLOCK.exec(fs.readFileSync(file, 'utf8'));
  if (!m) throw new Error(`no release-key block in ${file}`);
  return m[2].trim();
}
function embedKey(file, keyFile = PUBLIC_KEY) {
  const key = fs.readFileSync(keyFile, 'utf8').replace(/\r/g, '').trim();
  embeddedKey(file);
  fs.writeFileSync(file, fs.readFileSync(file, 'utf8').replace(KEY_BLOCK, (m, a, k, b) => `${a}RELEASE_KEY='${key}'${b}`));
}

// the signing key, once: the private key in ~/.sentrixa/release.key (600; SENTRIXA_KEY_DIR elsewhere), never in a repo; back it
// up: losing it means installs can no longer trust new releases. The public key in release-key.pem (committed). Never replaces
// a private key. A new key must be trusted where the old one was, or every release signed with it is refused: installs trust
// the key their nightwatch carries (the first release with a new key must be signed with the old one: not supported yet), and
// linexa-infra site.pull.key on get.sentrixa.fr's server.
function keygen() {
  const dir = process.env.SENTRIXA_KEY_DIR || path.join(os.homedir(), '.sentrixa');
  const priv = path.join(dir, 'release.key');
  if (fs.existsSync(priv)) throw new Error(`${priv} exists already: not replaced`);
  const { publicKey, privateKey } = crypto.generateKeyPairSync('ed25519');
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  fs.writeFileSync(priv, privateKey.export({ type: 'pkcs8', format: 'pem' }), { mode: 0o600 });
  fs.writeFileSync(PUBLIC_KEY, publicKey.export({ type: 'spki', format: 'pem' }));
  console.log(`private key: ${priv} (keep it safe, never share it)\npublic key:  ${PUBLIC_KEY} (commit it)`);
}

function main(argv) {
  const [cmd, ...rest] = argv;
  if (cmd === 'keygen') return keygen();
  if (cmd === 'sign') return cmdSign(opts(rest));
  if (cmd === 'verify') return cmdVerify(opts(rest));
  if (cmd === 'embed-key') { const o = opts(rest); return embedKey((o._ || [])[0], o.key); }
  if (cmd === 'embedded-key') return console.log(embeddedKey(rest[0]));
  if (cmd === 'cmp') {
    const [a, b] = rest;
    if (!VERSION.test(a || '') || !VERSION.test(b || '')) throw new Error('usage: cmp X.Y.Z X.Y.Z');
    return console.log(Math.sign(cmp(a, b)));
  }
  throw new Error('usage: node scripts/releases.js sign … | verify [--dir DIR] [--key PEM] | cmp A B | embed-key FILE | embedded-key FILE | keygen');
}

module.exports = { cmp, sign, verify, embedKey, embeddedKey, FILES, PRODUCT, VERSION };

if (require.main === module) {
  try { main(process.argv.slice(2)); } catch (e) { console.error(`  ✗ ${e.message}`); process.exit(1); }
}
