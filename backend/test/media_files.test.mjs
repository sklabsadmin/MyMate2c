// The media files themselves (media_files.js): every file the catalogue can
// send is in web/media/, and /media/<key> answers the way an iPhone's video
// player needs, which the static host on its own does not.

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { testEnv, loadWorker } from './harness.mjs';
import { SERVER_CATALOGUE } from '../src/catalogue.js';
import { parseRange } from '../src/media_files.js';

const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const MEDIA_DIR = path.join(ROOT, 'web', 'media');
const CLIP = 'characters/aphrodite/clips/c11.mp4';

/// The static host as it behaves: the file if there is one, with the whole
/// body whatever Range says, and index.html with a 200 if there is not.
function assetsFrom(dir) {
    const calls = [];
    return {
        calls,
        async fetch(request) {
            calls.push(request);
            const file = path.join(dir, decodeURIComponent(new URL(request.url).pathname));
            if (fs.existsSync(file) && fs.statSync(file).isFile()) {
                return new Response(fs.readFileSync(file), { headers: { 'content-type': 'application/octet-stream', etag: '"abc"' } });
            }
            return new Response('<html>the app</html>', { headers: { 'content-type': 'text/html; charset=utf-8' } });
        },
    };
}

async function get(pathname, { headers = {}, method = 'GET', assets = assetsFrom(path.join(ROOT, 'web')), host = 'chat.deeploveechoes.com' } = {}) {
    const worker = await loadWorker();
    const { env } = testEnv();
    const res = await worker.fetch(new Request(`https://${host}${pathname}`, { method, headers }),
        { ...env, ASSETS: assets }, { waitUntil() {}, passThroughOnException() {} });
    return { res, bytes: Buffer.from(await res.arrayBuffer()), assets };
}

test('every file the catalogue can send is in web/media, and nothing else but retired ones', () => {
    const wanted = new Set();
    for (const list of Object.values(SERVER_CATALOGUE.media)) {
        for (const m of list) {
            wanted.add(m.file);
            if (m.poster) wanted.add(m.poster);
        }
    }
    const have = new Set();
    const walk = (dir, prefix) => {
        for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
            if (entry.isDirectory()) walk(path.join(dir, entry.name), `${prefix}${entry.name}/`);
            else have.add(`${prefix}${entry.name}`);
        }
    };
    walk(MEDIA_DIR, '');
    // Files the catalogue no longer sends but that chat history still shows.
    // A sent photo keeps its file name, so removing one of these blanks it
    // in every chat that already has it.
    const retired = new Set([
        'characters/aphrodite/photos/22.jpg', // seaside_table before the 22-mythos crop (2026-12-15)
    ]);
    assert.deepEqual([...wanted].filter((f) => !have.has(f)), [], 'named in the catalogue, missing from web/media');
    assert.deepEqual([...have].filter((f) => !wanted.has(f) && !retired.has(f)), [], 'in web/media (so public and deployed) but not in the catalogue');
    assert.deepEqual([...retired].filter((f) => !have.has(f)), [], 'retired, but gone from web/media: old chats lose it');
});

test('wrangler sends /media/* to the worker first', () => {
    const config = fs.readFileSync(path.join(ROOT, 'wrangler.jsonc'), 'utf8');
    assert.match(config, /"run_worker_first":\s*\[[^\]]*"\/media\/\*"/);
});

test('a whole file: its type, open to other origins, cached for a year', async () => {
    const { res, bytes } = await get(`/media/${CLIP}`, { headers: { Origin: 'https://chat.deeplovepoems.com' } });
    const size = fs.statSync(path.join(MEDIA_DIR, CLIP)).size;
    assert.equal(res.status, 200);
    assert.equal(res.headers.get('content-type'), 'video/mp4');
    assert.equal(res.headers.get('accept-ranges'), 'bytes');
    assert.equal(res.headers.get('access-control-allow-origin'), '*');
    assert.equal(res.headers.get('cache-control'), 'public, max-age=31536000, immutable');
    assert.equal(res.headers.get('content-length'), String(size));
    assert.equal(bytes.length, size);
});

test('Range is answered with 206 and exactly those bytes', async () => {
    const whole = fs.readFileSync(path.join(MEDIA_DIR, CLIP));
    // Safari's probe.
    let r = await get(`/media/${CLIP}`, { headers: { Range: 'bytes=0-1' } });
    assert.equal(r.res.status, 206);
    assert.equal(r.res.headers.get('content-range'), `bytes 0-1/${whole.length}`);
    assert.equal(r.res.headers.get('content-length'), '2');
    assert.deepEqual(r.bytes, whole.subarray(0, 2));
    assert.equal(r.assets.calls[0].headers.get('range'), null, 'the static host is asked for the whole file');

    r = await get(`/media/${CLIP}`, { headers: { Range: 'bytes=1000-1999' } });
    assert.deepEqual(r.bytes, whole.subarray(1000, 2000));

    r = await get(`/media/${CLIP}`, { headers: { Range: 'bytes=1000-' } });
    assert.equal(r.res.headers.get('content-range'), `bytes 1000-${whole.length - 1}/${whole.length}`);
    assert.equal(r.bytes.length, whole.length - 1000);

    r = await get(`/media/${CLIP}`, { headers: { Range: 'bytes=-500' } });
    assert.deepEqual(r.bytes, whole.subarray(whole.length - 500));

    r = await get(`/media/${CLIP}`, { headers: { Range: `bytes=${whole.length}-` } });
    assert.equal(r.res.status, 416);
    assert.equal(r.res.headers.get('content-range'), `bytes */${whole.length}`);
});

test('HEAD gives the size and no body; a matching ETag gives 304', async () => {
    const size = fs.statSync(path.join(MEDIA_DIR, CLIP)).size;
    const head = await get(`/media/${CLIP}`, { method: 'HEAD' });
    assert.equal(head.res.status, 200);
    assert.equal(head.res.headers.get('content-length'), String(size));
    assert.equal(head.bytes.length, 0);
    const same = await get(`/media/${CLIP}`, { headers: { 'If-None-Match': '"abc"' } });
    assert.equal(same.res.status, 304);
});

test('a photo and a sticker get image types', async () => {
    assert.equal((await get('/media/characters/aphrodite/photos/23.jpg')).res.headers.get('content-type'), 'image/jpeg');
    assert.equal((await get('/media/characters/aphrodite/emoji/07.png')).res.headers.get('content-type'), 'image/png');
});

test('a file that is not there is a 404 nobody caches, never the app\'s page', async () => {
    const { res, bytes } = await get('/media/characters/aphrodite/clips/c99.mp4');
    assert.equal(res.status, 404);
    assert.equal(res.headers.get('cache-control'), 'no-store');
    assert.ok(!bytes.toString().includes('<html'));
});

test('odd paths are refused without asking the static host', async () => {
    for (const p of ['/media/', '/media/index.html', '/media/x/../../index.html.jpg'.replace('x/../../', 'x/..%2F'), '/media/A/b.jpg', '/media/a/b.svg', '/media/a%2Fb.jpg']) {
        const { res, assets } = await get(p);
        assert.equal(res.status, 404, p);
        assert.equal(assets.calls.length, 0, p);
    }
});

test('parseRange', () => {
    assert.deepEqual(parseRange('bytes=0-1', 10), { start: 0, end: 1 });
    assert.deepEqual(parseRange('bytes=5-', 10), { start: 5, end: 9 });
    assert.deepEqual(parseRange('bytes=-3', 10), { start: 7, end: 9 });
    assert.deepEqual(parseRange('bytes=5-99', 10), { start: 5, end: 9 });
    assert.deepEqual(parseRange('bytes=10-', 10), { unsatisfiable: true });
    assert.equal(parseRange('bytes=0-1,4-5', 10), null);
    assert.equal(parseRange(null, 10), null);
    assert.equal(parseRange('bytes=-0', 10), null);
});
