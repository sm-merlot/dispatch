#!/usr/bin/env node
// Gives a build that is on TestFlight to the testers outside: waits until Apple
// has processed it, says what is new, adds it to every external group and hands
// it in for Apple's review. Again is fine: it only does what is missing.
//
//   VERSION=0.133.0 [SINCE=0.130.0] [DRY_RUN=1] node scripts/testflight.js
//
// Env: APPLE_API_KEY_P8, APPLE_API_KEY_ID, APPLE_API_ISSUER_ID.
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const BUNDLE = 'com.scme0.dispatch';
const API = 'https://api.appstoreconnect.apple.com/v1';
const ALWAYS = "Please try chats, groups, calls and notifications. If something goes wrong, settings > About > Report a problem makes a file you can send us.";
const MOST = 4000;

/// -1, 0 or 1: 0.9.0 is before 0.10.0.
function compare(a, b) {
  const [x, y] = [a, b].map((v) => v.split('.').map(Number));
  return Math.sign(x[0] - y[0] || x[1] - y[1] || x[2] - y[2]);
}

/// What is new in a version, for Apple's testers: without what is about
/// other systems, which Apple doesn't want to read there. They last had [since],
/// and didn't see those in between.
function whatToTest(changelog, version, since) {
  const parts = changelog.split(/^## /m).filter((p) => {
    const of = p.split('\n')[0].trim();
    return of === version || since && /^\d+\.\d+\.\d+$/.test(of) && compare(of, since) > 0 && compare(of, version) < 0;
  }).join('');
  const lines = [...parts.matchAll(/^- (?:[0-9a-f]{7,}: )?(.+)$/gm)]
    .map((m) => {
      const said = m[1].split(/(?<=[.!?])\s+/);
      // What follows could be about that system, too.
      const other = said.findIndex((s) => /\b(Windows|Android|Google Play)\b/.test(s));
      return said.slice(0, other < 0 ? undefined : other).join(' ');
    })
    .filter(Boolean)
    .map((l) => `- ${l}`);
  // The last ones go when it is too long.
  while (lines.length && ['New:', ...lines, '', ALWAYS].join('\n').length > MOST) lines.pop();
  return lines.length ? ['New:', ...lines, '', ALWAYS].join('\n') : ALWAYS;
}

/// Apple takes a token for 20 minutes at most.
function token(env, now = Date.now()) {
  const part = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const at = Math.floor(now / 1000);
  const head = `${part({ alg: 'ES256', kid: env.APPLE_API_KEY_ID, typ: 'JWT' })}.${part({ iss: env.APPLE_API_ISSUER_ID, iat: at, exp: at + 900, aud: 'appstoreconnect-v1' })}`;
  return `${head}.${crypto.sign('sha256', Buffer.from(head), { key: env.APPLE_API_KEY_P8, dsaEncoding: 'ieee-p1363' }).toString('base64url')}`;
}

function client(env, fetched = fetch) {
  return async (method, what, body) => {
    const reply = await fetched(API + what, {
      method,
      headers: { Authorization: `Bearer ${token(env)}`, ...(body && { 'Content-Type': 'application/json' }) },
      body: body && JSON.stringify(body),
    });
    const text = await reply.text();
    if (!reply.ok) {
      const errors = (() => { try { return JSON.parse(text).errors ?? []; } catch { return []; } })();
      throw Object.assign(new Error(`${method} ${what.split('?')[0]}: ${reply.status} ${errors.map((e) => e.detail).join(' ')}`), { status: reply.status });
    }
    return text ? JSON.parse(text) : {};
  };
}

async function release({ ask, version, words, dry = false, wait = (ms) => new Promise((r) => setTimeout(r, ms)), log = console.log, tries = 90 }) {
  const app = (await ask('GET', `/apps?filter[bundleId]=${BUNDLE}`)).data[0];
  const groups = (await ask('GET', `/betaGroups?filter[app]=${app.id}&filter[isInternalGroup]=false`)).data;
  if (!groups.length) return log('No external group.');
  let failed = false;
  for (const platform of ['IOS', 'MAC_OS']) {
    const query = `/builds?filter[app]=${app.id}&filter[preReleaseVersion.version]=${version}&filter[preReleaseVersion.platform]=${platform}`
      + `&sort=-uploadedDate&limit=1&include=buildBetaDetail`;
    let found, state, outside;
    for (let i = 0; ; i++) {
      found = await ask('GET', query);
      state = found.data[0]?.attributes.processingState;
      outside = found.included?.[0]?.attributes.externalBuildState;
      // Valid comes a little before the rest of Apple knows the build.
      const ready = state === 'VALID' ? outside && outside !== 'PROCESSING' : state && state !== 'PROCESSING';
      if (ready || dry || i >= tries) break;
      await wait(30_000);
    }
    const it = found.data[0];
    log(`${platform}: build ${it?.attributes.version ?? '-'} is ${state ?? 'not there'}, ${outside ?? 'no state'}`);
    if (state !== 'VALID' || !outside) { failed ||= !dry; continue; }
    if (dry) continue;

    const texts = (await ask('GET', `/builds/${it.id}/betaBuildLocalizations`)).data;
    const attributes = { whatsNew: words };
    for (const t of texts) {
      // What someone wrote by hand stays.
      if (!t.attributes.whatsNew) await ask('PATCH', `/betaBuildLocalizations/${t.id}`, { data: { type: 'betaBuildLocalizations', id: t.id, attributes } });
    }
    if (!texts.length) {
      await ask('POST', '/betaBuildLocalizations', { data: { type: 'betaBuildLocalizations', attributes: { ...attributes, locale: 'en-US' }, relationships: { build: { data: { type: 'builds', id: it.id } } } } });
    }
    for (const g of groups) {
      await ask('POST', `/betaGroups/${g.id}/relationships/builds`, { data: [{ type: 'builds', id: it.id }] });
    }
    const review = (await ask('GET', `/betaAppReviewSubmissions?filter[build]=${it.id}`)).data[0];
    if (!review) {
      await ask('POST', '/betaAppReviewSubmissions', { data: { type: 'betaAppReviewSubmissions', relationships: { build: { data: { type: 'builds', id: it.id } } } } });
    }
    log(`${platform}: for ${groups.map((g) => g.attributes.name).join(', ')}; review: ${review?.attributes.betaReviewState ?? 'asked for'}`);
  }
  if (failed) throw new Error('Not every build was ready in time.');
}

module.exports = { whatToTest, token, client, release };

if (require.main === module) {
  const { VERSION, SINCE, DRY_RUN } = process.env;
  const words = whatToTest(fs.readFileSync(path.join(__dirname, '../app/CHANGELOG.md'), 'utf8'), VERSION, SINCE);
  console.log(`What to test:\n${words}\n`);
  release({ ask: client(process.env), version: VERSION, words, dry: DRY_RUN === '1' }).catch((e) => {
    console.error(`::error::${e.message}`);
    process.exit(1);
  });
}
