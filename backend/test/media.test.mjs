// Photos and stickers in a chat reply (media.js): the catalogue rules, and
// what a reply carries. Builds without the x-media header, and every
// character without a media list, must see exactly what they saw before.

import test from 'node:test';
import assert from 'node:assert/strict';
import { testEnv, loadWorker } from './harness.mjs';
import { SERVER_CATALOGUE, catalogueProblems, publicCatalogue } from '../src/catalogue.js';
import {
    mediaProblems, takeTaggedMedia, mediaPromptNote, mediaPayload, mediaFor, shownMediaIds, clientMediaKinds,
} from '../src/media.js';

const USER = 'user_1700000000789';
const KINDS = ['photo'];
const BASE = 'https://staging.yourfriend.club/media';

function env() {
    const { env, db } = testEnv();
    return { env: { ...env, REQUIRE_SIGNATURE: 'false', COIN_LEDGER: 'true', APP_SECRET: 's', OPENAI_API_KEY: 'k' }, db };
}

function stubOpenAi(t, content) {
    const original = globalThis.fetch;
    const bodies = [];
    globalThis.fetch = async (input, init) => {
        bodies.push(init && init.body ? String(init.body) : '');
        return new Response(JSON.stringify({
            choices: [{ message: { role: 'assistant', content } }],
            usage: { prompt_tokens: 5, completion_tokens: 5, total_tokens: 10 },
        }), { status: 200, headers: { 'content-type': 'application/json' } });
    };
    t.after(() => { globalThis.fetch = original; });
    return bodies;
}

async function chat(e, { headers = {}, metadata, character = 'aphrodite', content = 'What do you look like?' } = {}) {
    const worker = await loadWorker();
    const pending = [];
    const res = await worker.fetch(new Request('https://mythos.test/api/chat', {
        method: 'POST',
        headers: { 'content-type': 'application/json', 'x-user-id': USER, 'x-character-id': character, 'x-visit-id': 'v', ...headers },
        body: JSON.stringify({ messages: [{ role: 'user', content }], ...(metadata ? { metadata } : {}) }),
    }), e, { waitUntil(p) { pending.push(p); }, passThroughOnException() {} });
    const text = await res.text();
    await Promise.all(pending);
    return { status: res.status, json: JSON.parse(text) };
}

const NEW_APP = { 'x-media': 'photo' };

test('the shipped media list has nothing wrong with it, and the catalogue check runs it', () => {
    assert.deepEqual(mediaProblems(SERVER_CATALOGUE.media, SERVER_CATALOGUE.mediaBase), []);
    const broken = structuredClone(SERVER_CATALOGUE);
    broken.media.aphrodite.push({ id: 'selfie', kind: 'photo', file: 'x/a.jpg', label: 'L', when: 'W' });
    assert.ok(catalogueProblems(broken).some((p) => p.includes('listed twice')));
});

test('Aphrodite has her 10 photos, 15 stickers and 9 clips, nobody else has any', () => {
    const items = mediaFor(SERVER_CATALOGUE, 'aphrodite');
    assert.equal(items.filter((m) => m.file.includes('/photos/')).length, 10);
    const stickers = items.filter((m) => m.id.startsWith('emoji_'));
    assert.equal(stickers.length, 15);
    assert.ok(stickers.every((m) => m.aspect === 1 && m.file.endsWith('.png')));
    const clips = items.filter((m) => m.kind === 'video');
    assert.equal(clips.length, 9);
    assert.ok(clips.every((m) => m.poster === m.file.replace(/mp4$/, 'jpg')));
    // c03, c06 and c13 court the user out loud; she is a mentor here.
    assert.ok(!clips.some((m) => /c(03|06|13)\.mp4$/.test(m.file)));
    assert.deepEqual(Object.keys(SERVER_CATALOGUE.media), ['aphrodite']);
});

test('the media address is written once, and is TwinDM\'s public one', () => {
    assert.equal(SERVER_CATALOGUE.mediaBase, BASE);
    assert.equal(mediaPayload(mediaFor(SERVER_CATALOGUE, 'aphrodite')[0], SERVER_CATALOGUE.mediaBase).url,
        `${BASE}/characters/aphrodite/photos/23.jpg`);
});

test('the when lines and the media list stay off the public catalogue', () => {
    const pub = JSON.stringify(publicCatalogue('https://mythos.test'));
    assert.ok(!pub.includes('yourfriend.club'));
    assert.ok(!pub.includes('[send:'));
    assert.ok(!pub.includes('rose courtyard'));
    assert.deepEqual(publicCatalogue('https://mythos.test').media_characters, ['aphrodite'],
        'the app needs to know who has photos, so her selfie goes to the model, not the bundled portrait');
});

test('media rules catch the mistakes an editor makes', () => {
    const bad = (item, base = BASE) => mediaProblems({ x: [item] }, base);
    const ok = { id: 'a', kind: 'photo', file: 'x/a.jpg', label: 'L', when: 'W' };
    assert.deepEqual(bad(ok), []);
    assert.ok(bad({ ...ok, kind: 'audio' }).length, 'photos and videos only');
    assert.ok(bad({ ...ok, file: 'x/a.mp4' }).length, 'a photo is an image file');
    const clip = { ...ok, kind: 'video', file: 'x/a.mp4', poster: 'x/a.jpg', sound: true };
    assert.deepEqual(bad(clip), []);
    assert.ok(bad({ ...clip, file: 'x/a.jpg' }).length, 'a video is an mp4');
    assert.ok(bad({ ...clip, poster: undefined }).length, 'a video needs a poster');
    assert.ok(bad({ ...clip, sound: 'yes' }).length, 'sound is true or false');
    assert.ok(bad({ ...clip, file: 'premium/x/a.mp4' }).length, 'premium files need a signed link');
    assert.ok(bad({ ...ok, file: 'x/A.jpg' }).length, 'lower-case paths only');
    assert.ok(bad({ ...ok, label: '' }).length, 'label needed');
    assert.ok(bad({ ...ok, when: undefined }).length, 'when needed');
    assert.ok(bad({ ...ok, id: 'none' }).length, 'none is reserved');
    assert.ok(bad({ ...ok, aspect: 0 }).length, 'aspect is width/height');
    assert.ok(bad(ok, 'http://x').length, 'base must be https');
    assert.ok(bad(ok, 'https://x/media/').length, 'base has no trailing slash');
});

test('helpers: header, shown list, tags, note', () => {
    const req = (v) => new Request('https://x', { headers: v ? { 'x-media': v } : {} });
    assert.deepEqual(clientMediaKinds(req('photo')), ['photo']);
    assert.deepEqual(clientMediaKinds(req('photo,video,audio')), ['photo', 'video'], 'no voice notes in Mythos');
    assert.deepEqual(clientMediaKinds(req()), []);
    assert.deepEqual([...shownMediaIds({ shownMedia: ['selfie', 'BAD ID', 3] })], ['selfie']);

    const items = mediaFor(SERVER_CATALOGUE, 'aphrodite');
    const r = takeTaggedMedia('Look [send:selfie]\n[send:emoji_wave]', items, new Set(), KINDS);
    assert.equal(r.item.id, 'selfie', 'first valid tag wins');
    assert.equal(r.text, 'Look', 'every tag is stripped');
    assert.equal(takeTaggedMedia('Hi [send:none]', items, new Set(), KINDS).item, null);
    assert.equal(takeTaggedMedia('Hi [send:nope]', items, new Set(), KINDS).text, 'Hi');
    assert.equal(mediaPromptNote(items, new Set(items.map((m) => m.id)), KINDS), null, 'all shown: no note');
    assert.equal(mediaPayload({ ...items[0], rev: 2 }, BASE).url, `${BASE}/characters/aphrodite/photos/23.jpg?v=2`);
});

test('a reply tag becomes a photo for a new app and is stripped from the text', async (t) => {
    const { env: e } = env();
    stubOpenAi(t, 'Here I am, in my rose courtyard.\n[send:selfie]');
    const res = await chat(e, { headers: NEW_APP });
    assert.equal(res.status, 200);
    assert.equal(res.json.choices[0].message.content, 'Here I am, in my rose courtyard.');
    assert.deepEqual(res.json.media, [{
        id: 'selfie', kind: 'photo', url: `${BASE}/characters/aphrodite/photos/23.jpg`,
        label: 'A photo from Aphrodite', fallback: 'A photo from Aphrodite', aspect: 928 / 1152,
    }]);
});

test('a sticker arrives with a square aspect', async (t) => {
    const { env: e } = env();
    stubOpenAi(t, 'You sent it! I am so proud of you. [send:emoji_thumbs_up]');
    const res = await chat(e, { headers: NEW_APP, content: 'I finally texted him' });
    assert.equal(res.json.media[0].id, 'emoji_thumbs_up');
    assert.equal(res.json.media[0].aspect, 1);
    assert.match(res.json.media[0].url, /emoji\/08\.png$/);
});

test('a clip arrives with its poster and sound flag for an app that plays video', async (t) => {
    const { env: e } = env();
    const bodies = stubOpenAi(t, 'You are ready. [send:you_can_do_it]');
    const res = await chat(e, { headers: { 'x-media': 'photo,video' }, content: 'My exam is tomorrow' });
    assert.equal(res.json.choices[0].message.content, 'You are ready.');
    assert.deepEqual(res.json.media, [{
        id: 'you_can_do_it', kind: 'video', url: `${BASE}/characters/aphrodite/clips/c11.mp4`,
        label: 'A video from Aphrodite', fallback: 'A video from Aphrodite', aspect: 9 / 16,
        poster: `${BASE}/characters/aphrodite/clips/c11.jpg`, sound: true,
    }]);
    assert.ok(bodies.at(-1).includes('[send:you_can_do_it] (a video)'));
    assert.ok(bodies.at(-1).includes('PHOTOS, STICKERS AND VIDEOS YOU CAN SEND'));
});

test('a photos-only app (build 107) is never offered or sent a clip', async (t) => {
    const { env: e } = env();
    const bodies = stubOpenAi(t, 'You are ready. [send:you_can_do_it]');
    const res = await chat(e, { headers: NEW_APP, content: 'My exam is tomorrow' });
    assert.equal(res.json.choices[0].message.content, 'You are ready.');
    assert.equal(res.json.media, undefined);
    assert.ok(!bodies.at(-1).includes('[send:you_can_do_it]'));
    assert.ok(!bodies.at(-1).includes('VIDEOS YOU CAN SEND'));
});

test('an older app gets the reply untouched, tag and all, no media and no media prompt', async (t) => {
    const { env: e } = env();
    const bodies = stubOpenAi(t, 'Here I am [send:selfie]');
    const res = await chat(e);
    assert.equal(res.json.choices[0].message.content, 'Here I am [send:selfie]');
    assert.equal(res.json.media, undefined);
    assert.ok(!bodies.at(-1).includes('PHOTOS AND STICKERS'));
    assert.ok(!bodies.at(-1).includes('[send:'));
});

test('another character with a new app is untouched', async (t) => {
    const { env: e } = env();
    const bodies = stubOpenAi(t, 'Troy burned.');
    const res = await chat(e, { headers: NEW_APP, character: 'odysseus' });
    assert.equal(res.json.choices[0].message.content, 'Troy burned.');
    assert.equal(res.json.media, undefined);
    assert.ok(!bodies.at(-1).includes('PHOTOS AND STICKERS'));
});

test('a photo already shown in this chat is not sent again, but the tag is still stripped', async (t) => {
    const { env: e } = env();
    stubOpenAi(t, 'You have seen me already. [send:selfie]');
    const res = await chat(e, { headers: NEW_APP, metadata: { shownMedia: ['selfie'] } });
    assert.equal(res.json.choices[0].message.content, 'You have seen me already.');
    assert.equal(res.json.media, undefined);
});

test('the model is told what it may send, not what was shown, with a reminder by the message', async (t) => {
    const { env: e } = env();
    const bodies = stubOpenAi(t, 'Hi [send:none]');
    const res = await chat(e, { headers: NEW_APP, metadata: { shownMedia: ['market_day'] } });
    assert.equal(res.json.choices[0].message.content, 'Hi');
    const sent = JSON.parse(bodies.at(-1));
    const all = JSON.stringify(sent.messages);
    assert.ok(all.includes('PHOTOS AND STICKERS YOU CAN SEND'));
    assert.ok(all.includes('[send:selfie]'));
    assert.ok(!all.includes('[send:market_day]'), 'already shown');
    const lastUser = sent.messages.filter((m) => m.role === 'user').at(-1);
    assert.match(lastUser.content, /^What do you look like\?\n\n\[MEDIA:/);
});
