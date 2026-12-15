# Aphrodite's media on Mythos Live's own server: handover (2026-12-13)

Branch `feat/aphrodite-media-files`, on top of `feat/aphrodite-video`
(PR #27). Merge #27 first. Started by a TwinDM session, finished by the
session that owns the video work.

## Why

Adam, 2026-12-13: stop loading Aphrodite's photos, stickers and clips from
TwinDM's staging site. Put the files on Mythos Live's own web server, so they
go out with a normal deploy. No storage bucket for Mythos Live.

## What changed

- **Files:** `web/media/characters/aphrodite/`: 10 photos, 15 stickers, 9
  clips and their 9 posters. 43 files, 48 MB. Flutter copies `web/` into
  `build/web`, so they deploy with the web app. Every file is byte-for-byte
  what `staging.yourfriend.club` serves (sha256, all 43, 2026-12-13).
- **Worker:** new `backend/src/media_files.js` serves `/media/<key>`, and
  `wrangler.jsonc` sends `/media/*` to the worker first. The static host
  cannot be left to serve them:
  - It ignores `Range` and answers 200 with the whole file (checked on the
    live site with `main.dart.js`). iOS's video player will not play a clip
    from a server that does that.
  - A path with no file gets `index.html` with a 200.
  The worker reads the file through the `ASSETS` binding and answers `Range`
  with a 206, a missing file with a 404, and sets the type, a one-year cache
  and `Access-Control-Allow-Origin: *`.
- **Address:** `mediaBase` is now `https://chat.deeploveechoes.com/media`,
  the address the apps already call (`tool/ios_release.sh`). Comments and
  tests no longer name staging.
- **Check:** `backend/test/media_files.test.mjs` fails if the catalogue names
  a file that is not in `web/media/`, or if `web/media/` holds a file the
  catalogue does not name (it would be public).

## Five clips on this PC's kit are out of date

c02, c04, c10, c11 and c15 (the five with speech) in
`OneDrive\_KL-Labs\TwinMedia\CharMediaKits\Aphrodite\Clips` on the Windows PC
are an older export than staging's: 6.00 s against 6.04 s, smaller, and with
the index at the end of the file. The branch has staging's versions. Do not
re-copy those five from the PC's kit.

## What was run

- `npm test` 281 pass (9 new), `flutter test` 208 pass, `flutter analyze` no
  errors or warnings.
- `wrangler dev --local` with a real web build: `Range: bytes=0-1` and a
  mid-file range answer 206 with the right bytes, a missing clip is a 404, a
  whole clip matches staging's sha256, and the app's page is still served.
- Clips, a photo and a sticker drawn and played in a desktop browser from
  that local worker.

## Not run

- iPhone, iPad, Safari and Android. **Play one clip on an iPhone from the
  deployed site before the app release.** The range handling is tested, but
  only a phone proves it.
- The deployed site. Nothing here is deployed.

## Release

1. Merge #27, then this.
2. `npm run deploy`. Files, worker and `mediaBase` go out together in one
   version, so there is no window where the address is live and the files are
   not. The upload is 48 MB larger.
3. Check: `curl -s -o /dev/null -D - -H "Range: bytes=0-1" https://chat.deeploveechoes.com/media/characters/aphrodite/clips/c11.mp4`
   should say `206` and `Content-Range: bytes 0-1/2832476`.
4. Build 107 (live) starts getting its photos from the new address at once.
   Clips need the next app release.

## To know

- Photos sent before this keep `staging.yourfriend.club` addresses in
  people's chat history. The app now draws those from its own worker instead
  (`ownMediaUrl` in `dm_media.dart`): on the web from this deploy, in the
  apps from the next release. Build 107 still asks staging for them. Adam,
  2026-12-14: Mythos Live is never to depend on TwinDM except short term, and
  past conversations do not matter, so staging need not keep the files for
  build 107's sake.
- The files are in git for good once merged (48 MB).
- Every `/media/` request now runs the worker. The files are cached for a
  year by the app and the browser.
- Gift clips, voice notes, C01 and PG-B are still out: a file in `web/media/`
  is public.

## Open: `seaside_table` (photo 22)

Two notes from 2026-12-12 disagree. TwinDM's brief says Adam left it out of
Mythos Live (the photo is shot from the user's seat at a table for two).
`aphrodite-media-handover-2026-12-12.md` says Adam approved its reworded
line, and it is live on `main`. This branch keeps it, unchanged. To drop it:
remove the catalogue entry and `web/media/characters/aphrodite/photos/22.jpg`.
