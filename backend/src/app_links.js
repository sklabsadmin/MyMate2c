// The two files that let a /c/<character> link open the installed app instead
// of the browser: Apple's apple-app-site-association (universal links) and
// Google's assetlinks.json (Android App Links). Both phones fetch them from
// /.well-known/ on each domain the app claims, so the worker serves them on
// every chat.* host. The web app at /c/<id> stays the fallback for anyone
// without the app.

/// Team id and bundle id of the Mythos Live iOS app (SK Labs).
export const IOS_APP_ID = "TG5RWCPY3K.com.sklabs.mythoslive";

export const ANDROID_PACKAGE = "com.sklabs.mythoslive";

/// SHA-256 of the Play app-signing key: Play re-signs every install with it,
/// so this, not the upload key, is what a phone checks. Play Console → Test
/// and release → App integrity → App signing.
export const ANDROID_CERT_SHA256 = [
    "66:E7:48:B9:69:85:82:0E:D5:B8:D3:13:71:4D:DB:51:B0:CA:76:09:D7:01:9D:08:1A:04:EA:DB:04:61:2C:C0",
];

/// Only the campaign links open the app. Everything else on the domain
/// (admin, auth callbacks, the web app's own pages) stays in the browser.
export const APP_LINK_PATHS = ["/c/*"];

export function appleAppSiteAssociation() {
    return {
        applinks: {
            details: [
                {
                    appIDs: [IOS_APP_ID],
                    components: APP_LINK_PATHS.map((p) => ({ "/": p })),
                },
            ],
        },
    };
}

export function assetLinks() {
    return [
        {
            relation: ["delegate_permission/common.handle_all_urls"],
            target: {
                namespace: "android_app",
                package_name: ANDROID_PACKAGE,
                sha256_cert_fingerprints: ANDROID_CERT_SHA256,
            },
        },
    ];
}

/// The response for a /.well-known/ path, or null if it is not one of ours.
/// Apple wants application/json with no redirect, and the file at the exact
/// path (no .json extension).
export function serveAppLinkFile(pathname) {
    let body;
    if (pathname === "/.well-known/apple-app-site-association" || pathname === "/apple-app-site-association") {
        body = appleAppSiteAssociation();
    } else if (pathname === "/.well-known/assetlinks.json") {
        body = assetLinks();
    } else {
        return null;
    }
    return new Response(JSON.stringify(body), {
        headers: {
            "content-type": "application/json",
            "cache-control": "public, max-age=3600",
        },
    });
}
