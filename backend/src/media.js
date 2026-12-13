// Photos, stickers and video clips a personality sends in a chat reply
// (Aphrodite only, from 2026-12). Ported from TwinDM's backend/src/media.js,
// "Choosing what a DM sends": no voice notes, gift clips or signed links.
//
// Mythos Live stores none of these files. They are TwinDM's public files, read
// from catalogue.js `mediaBase` (https://staging.yourfriend.club/media), which serves
// them with Access-Control-Allow-Origin: * and a year-long immutable cache.
// Mythos Live has no binding, secret or deploy path into TwinDM: a plain URL
// is all it knows.
//
// The flow: a build sends the kinds it can draw (`x-media: photo,video`; build
// 107 sends only `photo` and is never offered a clip) and lists the ids already
// shown in this chat (metadata.shownMedia). The worker offers the model the
// unseen items of those kinds with their `when` lines, the model ends its reply
// with [send:<id>] or [send:none], and the worker strips the tag and attaches
// `media: [...]` to the reply. Builds without the header get none of this.

const MEDIA_ID = /^[a-z0-9_]{1,40}$/;
const IMAGE_FILE = /^[a-z0-9_-]+(\/[a-z0-9_-]+)*\.(jpg|jpeg|png|webp)$/;
const VIDEO_FILE = /^[a-z0-9_-]+(\/[a-z0-9_-]+)*\.mp4$/;
export const MEDIA_KINDS = ["photo", "video"];

/// Everything wrong with a `media` block and its base address, as sentences
/// (catalogueProblems adds them to its own).
export function mediaProblems(media, base) {
    const problems = [];
    const items = Object.entries(media || {});
    if (items.length && !(typeof base === "string" && /^https:\/\/[a-z0-9.-]+(\/[a-z0-9_-]+)*$/.test(base))) {
        problems.push("mediaBase: must be an https address with no trailing slash");
    }
    for (const [character, list] of items) {
        if (!MEDIA_ID.test(character)) { problems.push(`media.${character}: not an id`); continue; }
        if (!Array.isArray(list)) { problems.push(`media.${character}: must be a list`); continue; }
        const ids = new Set();
        for (const m of list) {
            const at = `media.${character} ${JSON.stringify(m && m.id)}`;
            if (!m || !MEDIA_ID.test(m.id || "")) { problems.push(`${at}: id must match ${MEDIA_ID}`); continue; }
            if (m.id === "none") problems.push(`${at}: "none" is the tag for sending nothing`);
            if (ids.has(m.id)) problems.push(`${at}: listed twice`);
            ids.add(m.id);
            if (!MEDIA_KINDS.includes(m.kind)) problems.push(`${at}: kind must be one of ${MEDIA_KINDS.join(", ")}`);
            if (m.kind === "video") {
                if (!VIDEO_FILE.test(m.file || "")) problems.push(`${at}: file must be a lower-case .mp4 path like characters/${character}/clips/c02.mp4`);
                if (!IMAGE_FILE.test(m.poster || "")) problems.push(`${at}: a video needs a poster image (what shows before it plays)`);
                if (m.sound !== undefined && typeof m.sound !== "boolean") problems.push(`${at}: sound must be true or false`);
            } else if (!IMAGE_FILE.test(m.file || "")) {
                problems.push(`${at}: file must be a lower-case image path like characters/${character}/photos/01.jpg`);
            }
            // TwinDM serves premium/ only from links it signs itself.
            if ([m.file, m.poster].some((f) => typeof f === "string" && f.startsWith("premium/"))) problems.push(`${at}: premium/ files cannot be loaded from here`);
            if (typeof m.label !== "string" || !m.label.trim()) problems.push(`${at}: needs a label`);
            if (typeof m.when !== "string" || !m.when.trim()) problems.push(`${at}: needs a when line (the model only sends what it is told fits)`);
            if (m.aspect !== undefined && !(typeof m.aspect === "number" && m.aspect > 0.2 && m.aspect < 5)) problems.push(`${at}: aspect must be width/height`);
            if (m.rev !== undefined && !(Number.isInteger(m.rev) && m.rev > 0 && m.rev < 1000)) problems.push(`${at}: rev must be a whole number`);
        }
    }
    return problems;
}

/// The kinds this client can draw, from its x-media header. Empty for builds
/// that send no header, which then behave exactly as before.
export function clientMediaKinds(request) {
    const raw = request.headers.get("x-media") || "";
    return raw.split(",").map((k) => k.trim()).filter((k) => MEDIA_KINDS.includes(k));
}

/// The ids already shown in this chat, as the client reports them.
export function shownMediaIds(bodyMetadata) {
    const list = bodyMetadata && Array.isArray(bodyMetadata.shownMedia) ? bodyMetadata.shownMedia : [];
    return new Set(list.filter((x) => typeof x === "string" && MEDIA_ID.test(x)).slice(0, 200));
}

const TAG = /\s*\[(?:send|photo|video|voice|audio|sticker)\s*:\s*([a-z0-9_]+)\s*\]/gi;

/// Strips every media tag from a reply and returns the first item it names
/// that may be sent now (known, not yet shown, a kind the client draws).
export function takeTaggedMedia(text, items, shown, kinds) {
    let found = null;
    const clean = String(text || "").replace(TAG, (_, id) => {
        const key = id.toLowerCase();
        if (!found) {
            const m = items.find((x) => x.id === key);
            if (m && !shown.has(m.id) && kinds.includes(m.kind)) found = m;
        }
        return "";
    }).trim();
    return { text: clean, item: found };
}

/// What the list is called in the prompt. A photos-only build keeps the
/// wording it has always had.
function menuName(kinds) {
    return kinds.includes("video") ? "PHOTOS, STICKERS AND VIDEOS YOU CAN SEND" : "PHOTOS AND STICKERS YOU CAN SEND";
}

/// A system note telling the model which items it may send now. Null when
/// there are none, so characters without media are untouched.
export function mediaPromptNote(items, shown, kinds) {
    const open = items.filter((m) => m.when && !shown.has(m.id) && kinds.includes(m.kind));
    if (!open.length) return null;
    const lines = open.map((m) => `- [send:${m.id}]${m.kind === "video" ? " (a video)" : ""}: ${m.when.trim()}`);
    return `${menuName(kinds)} (this replaces any line saying you cannot send photos${kinds.includes("video") ? " or videos" : ""}): `
        + "when one of these fits naturally, end that reply with its tag on its own, once, and never more than one per reply. "
        + "Never describe the tag, never promise anything you are not sending, and never mention gifts, coins or buying.\n"
        + lines.join("\n");
}

/// The line placed next to the user's latest message that points back at the
/// list: mid-prompt, the model mostly ignores it (TwinDM, 2026-11-30).
export function mediaReminder(kinds) {
    return `MEDIA: End this reply with exactly one tag on its own line. Check your ${menuName(kinds)} list: if an item fits `
        + "this message (a greeting, a goodbye, a question its photo answers, good news, a compliment, "
        + "or your reply uses that item's own words), the tag is that item's, like [send:selfie]. If nothing on the list clearly fits, "
        + "the tag is [send:none], and most replies are [send:none]. Never mention the tag.";
}

/// What the app receives for one item. `base` is catalogue.js `mediaBase`.
export function mediaPayload(m, base) {
    // `rev` changes the URL when a file is replaced under the same key, so
    // the year-long cached copy is dropped.
    const v = m.rev ? `?v=${m.rev}` : "";
    const out = { id: m.id, kind: m.kind, url: `${base}/${m.file}${v}`, label: m.label, fallback: m.label };
    if (m.aspect) out.aspect = m.aspect;
    if (m.poster) out.poster = `${base}/${m.poster}${v}`;
    if (m.sound) out.sound = true;
    return out;
}

/// A character's media list from the catalogue, or [].
export function mediaFor(catalogue, characterId) {
    const items = catalogue && catalogue.media && catalogue.media[characterId];
    return Array.isArray(items) ? items : [];
}
