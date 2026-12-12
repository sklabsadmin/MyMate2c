# Aphrodite sends photos and stickers: handover (2026-12-12)

Branch `feat/aphrodite-media`, from `origin/main` at `9572a0d`. This was built from
the TwinDM brief of 2026-12-11 and ported from TwinDM's `feat/dec-ai-characters-1`
at `34ecbb6`. The TwinDM repo was only read; nothing in it was changed.

## What changed

**Worker (`backend/`)**
- New `src/media.js`: a cut-down copy of TwinDM's "Choosing what a DM sends".
  It handles photos only and has no gifts, `after`, `fits`, video, audio or signing.
- `src/catalogue.js`:
  - `mediaBase: "https://staging.yourfriend.club/media"`. This is the only place the domain is written.
  - `media.aphrodite`: 10 photos and 15 stickers, with the same ids and files as TwinDM.
  - `mediaProblems` is part of `catalogueProblems`.
  - Aphrodite's `style` has one new sentence: she sometimes sends a photo or a
    sticker and never promises one.
  - The public catalogue now lists `media_characters` (ids only).
- `src/worker.js` (`/api/chat`):
  - Before the model call: the media note plus a reminder next to the user's latest
    message. The reminder is left off on gift turns.
  - After the call: the tag is stripped and `media: [...]` is added.
  - `x-media` was added to the allowed CORS headers.
  - `server_media` was added to `DELIVERY_ORIGINS`.
- Without the `x-media` header, and for every character except Aphrodite, nothing
  changes. The tests check this.

**App (`lib/`)**
- `ChatMessage.media` (a map) is saved and restored through `toJson`/`fromJson`,
  as the storage note asks.
- New `features/chat/presentation/dm_media.dart`:
  - `DmMedia` (photo only) and `stripMediaTags`.
  - `DmPhotoView`: retries at 2, 5 and 12 s, then offers "Tap to try again".
  - `dmMediaBubble`: photos at 62% of the screen width, capped at 320 px.
    Stickers are drawn unframed at 96–150 px. This differs from TwinDM on purpose:
    TwinDM draws stickers at the photo width.
- `openai_service.dart`:
  - Sends `x-media: photo` and `metadata.shownMedia`, and reads `media` into `lastMedia`.
  - Strips leftover tags.
  - A reply that is only a photo counts as a success, not as "trouble thinking".
- `chat_screen.dart`:
  - The photo is drawn after the reply's words, with a 1.1 s typing beat (origin `server_media`).
  - `_shownMediaIds()` is sent with each message.
  - A new bubble branch draws `message.media`.
  - Selfie conflict: the bundled portrait shortcut is skipped for any character
    listed in `RemoteCatalogue.current.mediaCharacters`, so Aphrodite never sends both.
    If the catalogue was never fetched, the list is empty and the portrait answers
    as it does today.
- `delivery_log.dart`: new `DeliveryOrigin.serverMedia`.
- New dependencies: `cached_network_image` and `flutter_cache_manager` (^3.4.1, the
  same as TwinDM). This regenerated `macos/Flutter/GeneratedPluginRegistrant.swift`.

## Reworded lines (approved by Adam, 2026-12-12)
These `when` lines were rewritten for the mentor persona. They differ from TwinDM's.
- `seaside_table`: now "asks what you like to eat, or tells you about a dinner or a
  date they are planning with someone". The line "across the table from them" was removed.
- `emoji_pout`: now "a date cancelled on them or a friend let them down, and you pout
  on their behalf". It used to be "someone cancels on you".
- `emoji_shy`: now "someone praises your advice or your wisdom". It used to be "a compliment".
- `emoji_wink`: now "teasing someone about the person they so obviously like".
- `emoji_heart`: now "good news about their love life, or about learning to love
  themselves". The phrase "truly sweet to you" was removed.
- Still open: the ten photos have not been looked at. They are not in either repo, but they
  can now be opened on staging. Check them against the persona.
  `seaside_table` and `moonlit_balcony` are the ones to look at closely.

## What was run
- `npm test`: 270 of 270 pass, including the new `backend/test/media.test.mjs`
  (12 tests). One existing catalogue test was updated for the new
  `media_characters` key.
- `flutter test`: 200 of 200 pass, including the new `test/dm_media_test.dart`
  (10 tests).
- `flutter analyze`: no errors or warnings. The info-level notes were already there.

## What could not be run
- A real conversation end to end: a phone or web build talking to a deployed worker
  and the real model. That needs the deploy below, which has not happened.
- The image loading itself on a device. All 25 files return 200 on
  `staging.yourfriend.club` (checked 2026-12-12). They are not on `yourfriend.club`.

## Order for release
1. **Files: done, on staging.** The TwinDM session relayed Adam's decision of
   2026-12-12 to take media from staging while live TwinDM is frozen. Check with:
   `curl -sI https://staging.yourfriend.club/media/characters/aphrodite/photos/23.jpg`
2. **Worker deploy.** This is safe before the app: old builds send no `x-media`.
   Deploy from the deploy thread on the Mac, not from a feature session.
3. **App release.** Bump the version, then release on iOS, Android and web
   (`docs/RELEASE-CHECKLIST-2026-11-18.md`). For App Review: the app now loads
   images from `staging.yourfriend.club`, so mention it in the review notes.

## Risks
- Staging is a test environment and can break briefly when TwinDM redeploys it.
- The photo URL is saved in chat history, so photos already sent keep pointing at
  staging even if `mediaBase` changes later. The files must stay there.
- If TwinDM renames or removes one of these files, Mythos shows the label box
  with "Tap to try again".
- Image requests from Mythos users are served and logged by TwinDM's worker.
- Mythos has no binding, secret or deploy path into TwinDM. It only reads public URLs.
