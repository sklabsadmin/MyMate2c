// The files that let a /c/<character> link open the installed app rather
// than the browser (app_links.js). Apple and Google each fetch theirs from
// /.well-known/ on the link's domain and refuse a redirect or a non-JSON body.

import test from 'node:test';
import assert from 'node:assert/strict';
import { loadWorker, testEnv } from './harness.mjs';

async function get(url) {
    const worker = await loadWorker();
    const { env } = testEnv();
    const assets = { async fetch() { return new Response('<html>the app</html>', { headers: { 'content-type': 'text/html' } }); } };
    return worker.fetch(new Request(url, { redirect: 'manual' }), { ...env, ASSETS: assets },
        { waitUntil() {}, passThroughOnException() {} });
}

for (const host of ['chat.deeploveechoes.com', 'chat.deeplovepoems.com']) {
    test(`${host} serves apple-app-site-association for /c/* only`, async () => {
        const res = await get(`https://${host}/.well-known/apple-app-site-association`);
        assert.equal(res.status, 200);
        assert.equal(res.headers.get('content-type'), 'application/json');
        const body = await res.json();
        const [detail] = body.applinks.details;
        assert.deepEqual(detail.appIDs, ['TG5RWCPY3K.com.sklabs.mythoslive']);
        assert.deepEqual(detail.components, [{ '/': '/c/*' }]);
    });

    test(`${host} serves assetlinks.json with the Play signing key`, async () => {
        const res = await get(`https://${host}/.well-known/assetlinks.json`);
        assert.equal(res.status, 200);
        assert.equal(res.headers.get('content-type'), 'application/json');
        const [link] = await res.json();
        assert.deepEqual(link.relation, ['delegate_permission/common.handle_all_urls']);
        assert.equal(link.target.package_name, 'com.sklabs.mythoslive');
        assert.equal(link.target.sha256_cert_fingerprints.length, 1);
        assert.match(link.target.sha256_cert_fingerprints[0], /^([0-9A-F]{2}:){31}[0-9A-F]{2}$/);
    });
}

test('an unknown /.well-known/ path falls through to the static host', async () => {
    const res = await get('https://chat.deeploveechoes.com/.well-known/security.txt');
    assert.equal(await res.text(), '<html>the app</html>');
});
