# Aphrodite sends video clips: handover (2026-12-12)

Branch `feat/aphrodite-video`, from `origin/main` at `7f4da01`. Follows
`aphrodite-media-handover-2026-12-12.md` (photos and stickers). The player is
ported from TwinDM's `dm_media.dart`.

## What changed
- **App:** new dependency `video_player` ^2.14.1. The app now sends
  `x-media: photo,video`. `DmVideoView` shows the poster, plays a clip that has
  just arrived (muted), and has a speaker button when the clip has sound.
  After a review on 2026-12-13 it differs from TwinDM's in three ways:
  - A clip from history is not loaded until it is tapped (TwinDM's downloads
    every clip that scrolls into view).
  - A clip that fails, while loading or part way through, goes back to its
    poster and play button, and a tap loads it again.
  - Turning sound on restarts the clip, so her line is heard from the start.
- **Worker:** `media.js` accepts `kind: "video"` (an .mp4 with a poster) and
  sends `poster` and `sound`. No migration, secret or wrangler var.
- **Catalogue:** 9 of TwinDM's 12 everyday Aphrodite clips. Her persona's style
  line now mentions a short video.
- Build 107 sends only `photo`: it is never offered a clip.

## Left out
- c03 "Good morning, my love.", c06 "I missed you.", c13 "Come here, my love.":
  she courts the user out loud, which her persona here rules out.
- Gift clips: they are under `premium/`, which TwinDM serves only from links it
  signs. Voice notes: not ported.

## What was run
- `npm test` 272 pass, `flutter test` 207 pass, `flutter analyze` no errors or
  warnings.
- Real clips from staging in a desktop browser (a test page drawing the chat
  bubble): autoplay muted, tap to play, sound, end of clip, failed load, and
  that a clip from history is not requested until tapped.

## Not run
- A full conversation with a deployed worker and the real model.
- iPhone, iPad and Android.

## Release
1. Deploy the worker (safe first).
2. Bump the version and release the app. Run `pod install` for iOS.

The clips load from `staging.yourfriend.club` (about 3 MB each); they are not
on `yourfriend.club`. The same staging risks as the photos apply.
