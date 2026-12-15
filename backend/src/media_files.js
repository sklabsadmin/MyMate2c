// Serving the media files themselves, at /media/<key>.
//
// The files are in web/media/ and go out with the web app as static assets
// (Adam, 2026-12-13: no storage bucket for Mythos Live). They are not left to
// the static host to serve, for two reasons found on 2026-12-13:
//
//   - It ignores Range and answers 200 with the whole file. iOS's video player
//     will not play a clip from a server that does that, and Safari asks for
//     bytes=0-1 first.
//   - A path with no file gets the app's index.html and a 200
//     (not_found_handling: single-page-application), which an app would keep
//     as if it were the photo.
//
// So wrangler.jsonc lists /media/* under run_worker_first, and this reads the
// file through the ASSETS binding and answers properly. The largest file is
// under 5 MB, so each is read whole and sliced.

const TYPES = {
    jpg: "image/jpeg",
    jpeg: "image/jpeg",
    png: "image/png",
    webp: "image/webp",
    mp4: "video/mp4",
};

/// The keys we serve: lower-case path segments and a known extension, the
/// same shape media.js allows in the catalogue. Anything else is a 404
/// without a lookup.
const KEY = /^[a-z0-9_-]+(\/[a-z0-9_-]+)*\.(jpg|jpeg|png|webp|mp4)$/;

/// Parses a single "bytes=a-b" / "bytes=a-" / "bytes=-n" range. Multi-range
/// and anything malformed returns null, which serves the whole file.
/// (TwinDM's, unchanged.)
export function parseRange(header, size) {
    const m = /^bytes=(\d*)-(\d*)$/.exec(header || "");
    if (!m || (m[1] === "" && m[2] === "")) return null;
    let start;
    let end;
    if (m[1] === "") {
        const n = Number(m[2]);
        if (n === 0) return null;
        start = Math.max(0, size - n);
        end = size - 1;
    } else {
        start = Number(m[1]);
        end = m[2] === "" ? size - 1 : Math.min(Number(m[2]), size - 1);
    }
    if (start > end || start >= size) return { unsatisfiable: true };
    return { start, end };
}

/// GET or HEAD /media/<key>.
export async function serveMediaFile(request, env, url) {
    // The web app is served on more than one domain and draws images on a
    // canvas, so the files must be readable across origins.
    const open = { "Access-Control-Allow-Origin": "*" };
    const notFound = () => new Response("Not found", { status: 404, headers: { ...open, "Cache-Control": "no-store" } });

    const key = url.pathname.slice("/media/".length);
    if (!env.ASSETS || !KEY.test(key)) return notFound();
    const asset = await env.ASSETS.fetch(new Request(new URL(url.pathname, url.origin)));
    // A missing file arrives as index.html.
    if (!asset.ok || (asset.headers.get("content-type") || "").startsWith("text/html")) {
        if (asset.body) await asset.body.cancel();
        return notFound();
    }

    const headers = {
        ...open,
        "Content-Type": TYPES[key.split(".").pop()],
        "Accept-Ranges": "bytes",
        // Names are permanent: a changed file gets a new name or a `rev`
        // (media.js mediaPayload), so the year-long cache is safe.
        "Cache-Control": "public, max-age=31536000, immutable",
    };
    const etag = asset.headers.get("etag");
    if (etag) headers.ETag = etag;
    if (etag && request.headers.get("If-None-Match") === etag) {
        if (asset.body) await asset.body.cancel();
        return new Response(null, { status: 304, headers });
    }

    const bytes = await asset.arrayBuffer();
    const size = bytes.byteLength;
    const range = parseRange(request.headers.get("Range"), size);
    if (range && range.unsatisfiable) {
        return new Response(null, { status: 416, headers: { ...headers, "Content-Range": `bytes */${size}` } });
    }
    const head = request.method === "HEAD";
    if (!range) {
        return new Response(head ? null : bytes, { status: 200, headers: { ...headers, "Content-Length": String(size) } });
    }
    const length = range.end - range.start + 1;
    return new Response(head ? null : bytes.slice(range.start, range.end + 1), {
        status: 206,
        headers: { ...headers, "Content-Length": String(length), "Content-Range": `bytes ${range.start}-${range.end}/${size}` },
    });
}
