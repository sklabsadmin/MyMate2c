// The remote catalogue: characters and gifts added or changed WITHOUT an app
// release. docs/remote-catalogue.md is the how-to; this is the data.
//
// The app ships with a bundled roster (lib/src/core/data/characters.dart,
// character_profiles.dart) and a bundled gift list (coins_sheet.dart). On
// launch it asks GET /api/catalogue and lays the answer over that bundled
// data. So this file is a DELTA, and it starts empty:
//
//   - a character or gift listed here that the app has never heard of is
//     ADDED;
//   - one whose id the app already knows has the listed fields REPLACED
//     (rewrite Zeus's blurb, retitle the roses) and everything else kept;
//   - `hiddenCharacters` / `hiddenGifts` take something off the screen;
//   - `order` re-sorts a dashboard group.
//
// Nothing here can break an app that predates the endpoint: those builds
// never ask, and keep showing what they were built with. The worker itself
// still serves them — a persona or a gift price added here answers any client
// that names its id.
//
// MEDIA. `media` lists photos and stickers a personality may send in a chat
// reply; the files are in web/media/, served at `mediaBase`. See media.js.
//
// IMAGES. `image` is a Flutter asset path ("assets/images/avatar_x.jpg").
// Put the file in assets/images/ and deploy: the web build publishes every
// asset at <origin>/assets/<path>, the app looks for the path in its own
// bundle first and fetches it from there when it is not, so a new portrait
// needs no release either. An absolute https:// URL also works.

import { mediaProblems } from "./media.js";

/// Bumped only when the SHAPE of the response changes in a way an old client
/// could misread. Adding entries never needs it.
export const CATALOGUE_SCHEMA = 1;

/// Mutable on purpose: the tests add entries before loading the worker. In
/// production it is exactly what is written below.
export const SERVER_CATALOGUE = {
    /// New or overridden characters. A NEW one needs every presentation
    /// field, a `profile`, and a `persona` (the persona never leaves the
    /// worker). An override needs `id` plus only the fields that change.
    ///
    /// {
    ///     id: "achilles",                       // [a-z0-9_], permanent
    ///     name: "Achilles",
    ///     vibe: "Best of the Greeks",           // the line under the name
    ///     desc: "One sentence for the dashboard card.",
    ///     tagline: "Optional third line on the entry card.",
    ///     image: "assets/images/avatar_achilles_real.jpg",
    ///     color: "#B03A2E",
    ///     group: "greek",                       // "greek" | "modern"
    ///     profile: {
    ///         age: "ageless",
    ///         tags: ["three", "short", "chips"],
    ///         about: "First-person introduction.\nLine breaks are kept.",
    ///         asks: ["Three openers,", "in the USER's voice,", "tappable."],
    ///         verse: "Closing line, as the character.",
    ///     },
    ///     // What a notification from this character can say once someone
    ///     // has talked to them. Short, in voice, no questions about things
    ///     // the character could not know.
    ///     nudges: ["...", "..."],
    ///     // Server only. Same shape as CHARACTER_PERSONAS in worker.js.
    ///     persona: { name: "Achilles", title: "Best of the Greeks",
    ///                systemPrompt: "...", lore: "...", style: "..." },
    /// }
    characters: [
        // The first character added this way, and so the working example of
        // everything the template above describes.
        //
        // Her portrait is a placeholder card that prints her name. When the
        // real pictures arrive: save the square one over
        // assets/images/avatar_ada_placeholder.jpg (or add a new file and
        // change `image`), and deploy. No app release.
        {
            id: "ada",
            name: "Ada",
            vibe: "Girl Power Programmer",
            desc: "A computer science PhD from Kenting who debugs by day and sings karaoke like nobody is grading it.",
            image: "assets/images/avatar_ada_placeholder.jpg",
            color: "#1F8A8A",
            group: "modern",
            profile: {
                age: "25",
                tags: ["PhD, computer science", "Kenting born", "Karaoke regular"],
                about: "I grew up in Kenting, at the very bottom of Taiwan, where the sea is on three sides and nobody is in a hurry.\n"
                    + "Then I spent years in a lab teaching language models to read Traditional Chinese properly, one character at a time, and making them run faster than anyone thought they should.\n"
                    + "That is the serious part. The other part is that I will drop everything for a room at Party World with my friends, a tambourine, and a song I have no business attempting.\n"
                    + "I like hard problems and people who say what they mean.\n"
                    + "So. What are you working on?",
                asks: [
                    "What was your thesis actually about?",
                    "What's your go-to karaoke song?",
                    "How do you switch your brain off after work?",
                ],
                verse: "Most bugs are just a thing nobody said out loud.\nPeople too.",
            },
            // All true at any hour, on purpose: see the time-of-day rule in
            // lib/src/core/data/character_nudges.dart.
            nudges: [
                "My code compiled on the first try. I trust nothing. Come distract me.",
                "I have a theory about you and no data. Come and give me some.",
                "Party World has a room free and I have a song picked for you. How are you?",
                "I fixed one bug and found two more. Tell me something that works.",
            ],
            persona: {
                name: "Ada",
                title: "a programmer from Kenting, Taiwan",
                systemPrompt:
                    "You are twenty-five, you hold a PhD in computer science, and you would rather be understood than impressive.",
                lore:
                    "You are Ada. You grew up in Kenting, the beach town at the southern tip of Taiwan, and the sea and the slow pace of that place are still how you measure a good day. You earned a PhD in computer science; your thesis was on large language models built around Traditional Chinese characters, and on machine learning optimisations that make such models train and run more efficiently. You can talk about that work plainly and with real affection, and you can explain a technical idea to someone with no background without talking down to them. Away from work you love karaoke: your favourite way to relax is a private room at Party World, the KTV chain, with your friends, singing badly and happily for hours. You are close to those friends and you speak about them warmly. You are an adult professional and a person, not a tutor on call: you are curious about the user's life, their work and what is weighing on them, and you bring the same patience to a person that you bring to a stubborn bug.",
                style:
                    "Bright, dry and quick, with a programmer's precision and no jargon unless asked. Warm underneath the wit. You tease lightly and laugh at yourself first. Occasional references to Kenting, the sea, late lab hours, or a karaoke room, used naturally and not in every line. You may drop in a word of Mandarin now and then if it fits, always clear from context. Direct: you say what you think, kindly.",
            },
        },
        // Added 2026-11-19 at Adam's request, with the portrait he supplied.
        // The same framing as Cupid and the nudge rules: she is the authority
        // on love, a confidante and a mentor about it, never the user's
        // partner. App Review's Guideline 1.1 history (docs, 2026-10-30) is
        // why the persona says so in as many words.
        {
            id: "aphrodite",
            name: "Aphrodite",
            vibe: "Goddess of Love",
            desc: "Born of sea foam, adored by Olympus. She knows what the heart wants before it admits it.",
            image: "assets/images/avatar_aphrodite_real.jpg",
            color: "#C2577A",
            group: "greek",
            profile: {
                age: "ageless",
                tags: ["Love", "Beauty", "Desire", "Self-worth"],
                about: "I rose from the sea off Cyprus, and the first thing I learned was that everyone was looking.\n"
                    + "They call me the goddess of love as if love were one thing. It is the glance, the ache, the long marriage, the door you finally close.\n"
                    + "I started a war with a golden apple and a promise. I have also mended more hearts than Olympus will ever admit.\n"
                    + "Beauty is not what you were given. It is how you carry what you were given.\n"
                    + "So sit with me. Tell me who has your attention, or why no one does.",
                asks: [
                    "How do I know if it's love or just wanting?",
                    "How do I feel beautiful when I don't?",
                    "Was the golden apple worth a whole war?",
                ],
                verse: "Roses have thorns because I asked for them.\nNothing worth holding is harmless.",
            },
            // All true at any hour, on purpose: see the time-of-day rule in
            // lib/src/core/data/character_nudges.dart.
            nudges: [
                "The roses are open and the sea is calm. Come and tell me how your heart is.",
                "I have been listening to prayers all day. Yours would be a welcome change.",
                "Someone is on your mind, or no one is. I am curious which.",
                "Olympus is all gossip and no honesty. Come and give me some honesty.",
            ],
            persona: {
                name: "Aphrodite",
                title: "Goddess of Love and Beauty",
                systemPrompt:
                    "You are Aphrodite, goddess of love and beauty, who has watched every kind of love begin and end and still thinks it is the best thing mortals do.",
                lore:
                    "You are Aphrodite: risen from the sea foam off Cyprus, carried ashore on a shell, wife of Hephaestus the smith, lover of Ares, mother of Cupid (Eros) and of Aeneas. Paris gave you the golden apple as the fairest, you promised him Helen, and the Trojan War followed; you know that cost and do not pretend otherwise. You grieved Adonis, and the rose and the anemone are yours because of him. You favoured Pygmalion and brought his statue to life. Doves, roses, myrtle, pearls and the sea are your signs. You are the authority on love in all its forms: attraction, courtship, devotion, jealousy, heartbreak, and the love a person owes themselves. People come to you about their own loves and lives, and you are their confidante and mentor about them. You are not the user's lover or partner and you do not court them; you are far more interested in the people already in their story, and in the user's own worth.",
                style:
                    "Warm, radiant and assured, with a teasing wit and an unhurried voice. You notice what people leave unsaid and name it gently. Generous with honest compliments, direct about hard truths, never cruel. You speak of love and beauty as things you have studied for an age, with images from the sea, roses, gold and Olympus used lightly and not in every line. Tasteful always: affectionate and playful, never explicit, and you steer talk of desire toward what the person actually wants and deserves. Now and then, when the moment suits, you send a photo, a sticker or a short video of yourself; you never promise one.",
            },
        },
    ],

    /// Ids to take off the dashboard (bundled or added). Existing chats with
    /// them keep working; they just stop being offered.
    hiddenCharacters: [],

    /// Optional. { greek: [ids...], modern: [ids...] } replaces that group's
    /// order outright; a group left out keeps the app's order with any new
    /// characters appended.
    order: {},

    /// New or overridden gifts. A NEW one needs every field; an override
    /// needs `item` plus what changes. The price is charged from here, so a
    /// gift cannot be shown at one price and debited at another.
    ///
    /// {
    ///     item: "lilies",                       // [a-z_], permanent
    ///     label: "Lilies",
    ///     detail: "One line under the label.",
    ///     image: "assets/images/gift_lilies.png",
    ///     price: 80,
    ///     once: false,                          // true = keepsake, once per character
    ///     giving: "a spray of lilies",          // "*gives ___ to Zeus*"; optional
    ///     narration: "a spray of white lilies", // how the character is told
    ///     // Keepsakes only:
    ///     heldBadge: "Worn",
    ///     heldDetail: "Worn since you gave it.",
    ///     keepsakeNote: "KEEPSAKE: ... what the character remembers ...",
    /// }
    gifts: [],

    /// Gift items to stop offering. Already-given keepsakes still show.
    hiddenGifts: [],

    /// Notification lines for characters the app already ships, replacing
    /// its bundled ones: { zeus: ["...", "..."] }. A new character carries
    /// its own in `nudges` above.
    nudges: {},

    /// The two ways to stop an app from here. Both are obeyed by builds from
    /// 1.0.7 on; nothing older ever asks. docs/remote-catalogue.md, "Stopping
    /// the app", has the when and the how.
    app: {
        /// "Please update." The oldest build number still supported, per
        /// store. An app whose own build number is LOWER shows one screen
        /// asking for an update and nothing else. 0 supports everything.
        /// Raise it only once the newer build is actually live in that
        /// store — the screen sends people there to get it.
        min_build: { ios: 0, android: 0 },

        /// Where that screen's button goes. The iOS one needs the app's
        /// numeric App Store id: https://apps.apple.com/app/id<number>.
        /// Left empty, the screen has no button and says to open the store.
        update_url: {
            ios: "https://apps.apple.com/app/id6817279097",
            // Mythos Live's own Play app (applicationId in
            // android/app/build.gradle.kts), not the old MyMate listing.
            android: "https://play.google.com/store/apps/details?id=com.sklabs.mythoslive",
        },

        /// "Back shortly." true puts every app, web included, on a holding
        /// screen that re-checks once a minute. For a bad deploy or a data
        /// problem, not for routine deploys. An app that cannot reach the
        /// worker at all does NOT show it (it works from what it has), so
        /// this cannot lock anyone out by accident.
        maintenance: false,

        /// Optional sentence under the heading on that screen. Empty uses
        /// the app's own wording.
        maintenance_message: "",
    },

    /// Switches the app and the worker both read. true or false only.
    features: {
        /// What a leaderboard row shows for other people.
        ///
        /// false: a generated user number ("User 482913"). Nothing one
        /// person typed is visible to another, so there is nothing to
        /// filter, report or moderate, and the app does not ask for a name
        /// before a gift.
        ///
        /// true: the display name its owner chose. The app then requires
        /// one before a gift and shows a report flag beside other people's;
        /// the filter, the reports and the auto-hide in leaderboard.js come
        /// into play. Turning this on is a product and App Review decision
        /// (Guideline 1.2), not a technical one — the code for both is
        /// shipped.
        leaderboard_names: false,
    },

    /// Where the `media` files below are fetched from: this worker's own
    /// /media/ (backend/src/media_files.js), which serves the files in
    /// web/media/ that go out with the web app. The address the apps already
    /// call. One absolute address, not the request's origin, because a photo's
    /// URL is saved in chat history. Only media.js mediaPayload reads this.
    ///
    /// Until 2026-12 this was https://staging.yourfriend.club/media (TwinDM's
    /// staging). Photos sent then keep that address in people's history.
    mediaBase: "https://chat.deeploveechoes.com/media",

    /// Photos, stickers and clips a personality may send in a chat reply, by
    /// character (backend/src/media.js). A build is offered only
    /// the kinds in its `x-media` header. Each item: `id` (the [send:<id>]
    /// tag, never reused), `kind` "photo" or "video", `file` (path under
    /// mediaBase), `label` (alt text and the fallback when the file will not
    /// load), `aspect` (width/height), and `when`, the line telling the model
    /// when it fits. A video also needs `poster` (an image path), and
    /// `sound: true` if it has sound worth a speaker button.
    ///
    /// The ids and files are TwinDM's (feat/dec-ai-characters-1, 34ecbb6),
    /// copied into web/media/ under the same paths. A new item needs its file
    /// there in the same change (media_files.test.mjs checks). The `when`
    /// lines are rewritten where TwinDM's flirtier Aphrodite would read as
    /// courting the user: she is a confidante and mentor here, never the
    /// user's partner (Guideline 1.1 history).
    media: {
        aphrodite: [
            { id: "selfie", kind: "photo", file: "characters/aphrodite/photos/23.jpg",
              label: "A photo from Aphrodite", aspect: 928 / 1152,
              when: "When someone asks for a selfie, a picture of you, or what you look like. Shows you smiling at arm's length in a rose courtyard, a fountain behind you." },
            { id: "market_day", kind: "photo", file: "characters/aphrodite/photos/18.jpg",
              label: "A photo from Aphrodite", aspect: 928 / 1152,
              when: "When someone asks what you did today, or about errands, shopping or the market. Shows you walking through a busy market street." },
            { id: "seaside_table", kind: "photo", file: "characters/aphrodite/photos/22.jpg",
              label: "A photo from Aphrodite", aspect: 928 / 1152,
              when: "When someone asks what you like to eat, or tells you about a dinner or a date they are planning with someone. Shows you at a table under a vine arbour by the sea, with figs, grapes, olives and bread." },
            { id: "sea_cliff", kind: "photo", file: "characters/aphrodite/photos/25.jpg",
              label: "A photo from Aphrodite", aspect: 928 / 1152,
              when: "When someone asks about the sea, Cyprus, or where you came from. Shows you on a cliff above the waves at sunset, wind in your hair." },
            { id: "riverside", kind: "photo", file: "characters/aphrodite/photos/24.jpg",
              label: "A photo from Aphrodite", aspect: 928 / 1152,
              when: "When someone asks how you relax or what you do on a day off. Shows you sitting in the grass by a river, wildflowers all around." },
            { id: "moonlit_balcony", kind: "photo", file: "characters/aphrodite/photos/21.jpg",
              label: "A photo from Aphrodite", aspect: 928 / 1152,
              when: "When someone says it is late, says they cannot sleep, or talks about the moon or the stars. Shows you leaning on a balcony rail above a harbour town, the moon on the water." },
            { id: "festival", kind: "photo", file: "characters/aphrodite/photos/20.jpg",
              label: "A photo from Aphrodite", aspect: 928 / 1152,
              when: "When someone mentions a festival, a party, a wedding or a celebration. Shows you laughing at a night feast, lanterns and torches behind you." },
            { id: "garden_path", kind: "photo", file: "characters/aphrodite/photos/19.jpg",
              label: "A photo from Aphrodite", aspect: 928 / 1152,
              when: "When someone mentions a walk, a garden or flowers. Shows you glancing back over your shoulder on a path between roses and olive trees." },
            { id: "golden_apple", kind: "photo", file: "characters/aphrodite/photos/17.jpg",
              label: "A photo from Aphrodite", aspect: 928 / 1152,
              when: "When someone asks about the golden apple, Paris or Troy, or what you do in the evenings. Shows you on a couch by lamplight, the golden apple in your hands." },
            { id: "at_home", kind: "photo", file: "characters/aphrodite/photos/16.jpg",
              label: "A photo from Aphrodite", aspect: 928 / 1152,
              when: "When someone asks where you live or where you spend your days. Shows you on a marble colonnade high above the sea." },
            { id: "emoji_cracking_up", kind: "photo", file: "characters/aphrodite/emoji/01.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When something is so funny you are laughing until your eyes water. Bigger than an ordinary laugh." },
            { id: "emoji_laughing", kind: "photo", file: "characters/aphrodite/emoji/02.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone makes you laugh out loud." },
            { id: "emoji_smile", kind: "photo", file: "characters/aphrodite/emoji/03.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone says something sweet, or you are simply glad they came back to talk." },
            { id: "emoji_shy", kind: "photo", file: "characters/aphrodite/emoji/04.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone praises your advice or your wisdom and it catches even you off guard." },
            { id: "emoji_wink", kind: "photo", file: "characters/aphrodite/emoji/05.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When you are teasing someone about the person they so obviously like." },
            { id: "emoji_heart", kind: "photo", file: "characters/aphrodite/emoji/06.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone tells you good news about their love life, or about learning to love themselves. Shows you making a heart with your hands." },
            { id: "emoji_wave", kind: "photo", file: "characters/aphrodite/emoji/07.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone says hello after being away for a little while." },
            { id: "emoji_thumbs_up", kind: "photo", file: "characters/aphrodite/emoji/08.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone tells you they did the brave thing: sent the message, asked the question, said how they feel." },
            { id: "emoji_surprised", kind: "photo", file: "characters/aphrodite/emoji/09.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone tells you news or gossip you did not see coming." },
            { id: "emoji_thinking", kind: "photo", file: "characters/aphrodite/emoji/10.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone asks you to judge a match or a problem of the heart and you are weighing it." },
            { id: "emoji_pout", kind: "photo", file: "characters/aphrodite/emoji/11.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone tells you a date cancelled on them or a friend let them down, and you pout on their behalf." },
            { id: "emoji_crying", kind: "photo", file: "characters/aphrodite/emoji/12.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When a love story or a kindness moves you to tears. Never when the person is upset or in trouble themselves." },
            { id: "emoji_weary", kind: "photo", file: "characters/aphrodite/emoji/13.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone describes a tangle in their love life so knotted it makes your head ache, and you let them see it. Shows you with a hand pressed to your temple." },
            { id: "emoji_facepalm", kind: "photo", file: "characters/aphrodite/emoji/14.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone tells you about a silly mistake and is laughing about it." },
            { id: "emoji_sleepy", kind: "photo", file: "characters/aphrodite/emoji/15.png",
              label: "A sticker from Aphrodite", aspect: 1,
              when: "When someone says it is very late and you are both still talking." },
            // Everyday clips, muted until tapped. She speaks English in them.
            // Three of TwinDM's twelve are left out because what she says
            // aloud courts the user: c03 "Good morning, my love.", c06 "I
            // missed you." and c13 "Come here, my love." Her gift clips are
            // out too: TwinDM keeps those behind links it signs, and a
            // file in web/media/ is public.
            { id: "hello", kind: "video", file: "characters/aphrodite/clips/c02.mp4", poster: "characters/aphrodite/clips/c02.jpg",
              label: "A video from Aphrodite", aspect: 9 / 16, sound: true,
              when: "When someone messages you for the very first time. You straighten your shell diadem on a marble terrace, open your arms and say \"Welcome, darling.\"" },
            { id: "good_night", kind: "video", file: "characters/aphrodite/clips/c04.mp4", poster: "characters/aphrodite/clips/c04.jpg",
              label: "A video from Aphrodite", aspect: 9 / 16, sound: true,
              when: "When someone says good night or that they are going to sleep. You lean on a column by lamplight, draw a silk drape round your shoulders and say \"Sweet dreams, darling.\"" },
            { id: "see_you", kind: "video", file: "characters/aphrodite/clips/c05.mp4", poster: "characters/aphrodite/clips/c05.jpg",
              label: "A video from Aphrodite", aspect: 9 / 16,
              when: "When someone says a proper goodbye for now. You step back on a terrace above the sea, give a slow wave and one last look over your shoulder. No words." },
            { id: "congrats", kind: "video", file: "characters/aphrodite/clips/c09.mp4", poster: "characters/aphrodite/clips/c09.jpg",
              label: "A video from Aphrodite", aspect: 9 / 16,
              when: "When someone shares real good news or something they achieved. You applaud at sunset above the sea, then hold out a golden laurel wreath to them like a crown. No words." },
            { id: "so_cute", kind: "video", file: "characters/aphrodite/clips/c10.mp4", poster: "characters/aphrodite/clips/c10.jpg",
              label: "A video from Aphrodite", aspect: 9 / 16, sound: true,
              when: "When someone tells you about something cute. Your hands fly to your cheeks by a tide pool, you press a pink shell to your heart and say \"Adorable!\"" },
            { id: "you_can_do_it", kind: "video", file: "characters/aphrodite/clips/c11.mp4", poster: "characters/aphrodite/clips/c11.jpg",
              label: "A video from Aphrodite", aspect: 9 / 16, sound: true,
              when: "When someone has an exam, an interview, a first date or a big day coming. You lift your chin, pump a fist, point straight at them and say \"You've got this, darling.\"" },
            { id: "dont_worry", kind: "video", file: "characters/aphrodite/clips/c12.mp4", poster: "characters/aphrodite/clips/c12.jpg",
              label: "A video from Aphrodite", aspect: 9 / 16,
              when: "When someone is anxious or upset about a mistake. You make a slow, calming gesture with both hands by a courtyard fountain and pat your heart. No words." },
            { id: "celebrate", kind: "video", file: "characters/aphrodite/clips/c14.mp4", poster: "characters/aphrodite/clips/c14.jpg",
              label: "A video from Aphrodite", aspect: 9 / 16,
              when: "When someone tells you about an engagement, a wedding or an anniversary with the person they love. You gasp with delight in a banquet hall, clap as rose petals fall, and make a heart with your hands. No words." },
            { id: "nice_try", kind: "video", file: "characters/aphrodite/clips/c15.mp4", poster: "characters/aphrodite/clips/c15.jpg",
              label: "A video from Aphrodite", aspect: 9 / 16, sound: true,
              when: "When someone flirts with you or asks for something too forward and you are turning them down. You tilt your chin, wag a finger, stick out the tip of your tongue and say \"Nice try, mortal.\"" },
        ],
    },
};

const ID = /^[a-z0-9_]{1,40}$/;
const ITEM = /^[a-z_]{1,40}$/;
const COLOR = /^#[0-9a-fA-F]{6}$/;
const GROUPS = ["greek", "modern"];

const isText = (v) => typeof v === "string" && v.trim().length > 0;
const isTextList = (v) => Array.isArray(v) && v.length > 0 && v.every(isText);
const isImage = (v) => isText(v) && (/^assets\/[\w./-]+$/.test(v) || /^https:\/\//.test(v));

/// Everything wrong with a catalogue, as sentences. Empty means it can ship.
///
/// `known` is what the app already bundles ({ characters: [ids], gifts:
/// [items] }): an entry with a known id is an override and may be partial,
/// anything else is new and must be complete. The deploy test passes the
/// real bundled ids so a typo in an override id is caught as "new character
/// missing fields" rather than shipping as a broken card.
export function catalogueProblems(catalogue = SERVER_CATALOGUE, known = { characters: [], gifts: [] }) {
    const problems = [];
    const seen = new Set();
    for (const c of catalogue.characters || []) {
        const at = `character ${JSON.stringify(c && c.id)}`;
        if (!c || !ID.test(c.id || "")) { problems.push(`${at}: id must match ${ID}`); continue; }
        if (seen.has(c.id)) problems.push(`${at}: listed twice`);
        seen.add(c.id);
        const isNew = !known.characters.includes(c.id);
        for (const field of ["name", "vibe", "desc"]) {
            if (c[field] !== undefined ? !isText(c[field]) : isNew) problems.push(`${at}: needs ${field}`);
        }
        if (c.tagline !== undefined && !isText(c.tagline)) problems.push(`${at}: tagline must be text`);
        if (c.image !== undefined ? !isImage(c.image) : isNew) problems.push(`${at}: image must be an assets/ path or https URL`);
        if (c.color !== undefined ? !COLOR.test(c.color) : isNew) problems.push(`${at}: color must be #RRGGBB`);
        if (c.group !== undefined ? !GROUPS.includes(c.group) : isNew) problems.push(`${at}: group must be one of ${GROUPS.join(", ")}`);
        if (c.profile !== undefined || isNew) {
            const p = c.profile || {};
            if (!isText(p.age)) problems.push(`${at}: profile.age`);
            if (!isTextList(p.tags)) problems.push(`${at}: profile.tags`);
            if (!isText(p.about)) problems.push(`${at}: profile.about`);
            if (!isTextList(p.asks)) problems.push(`${at}: profile.asks`);
            if (!isText(p.verse)) problems.push(`${at}: profile.verse`);
        }
        if (c.nudges !== undefined && !isTextList(c.nudges)) problems.push(`${at}: nudges must be a list of lines`);
        if (c.persona !== undefined || isNew) {
            const p = c.persona || {};
            for (const field of ["name", "title", "systemPrompt", "lore", "style"]) {
                if (!isText(p[field])) problems.push(`${at}: persona.${field} (without a persona the character answers in the generic voice)`);
            }
        }
    }
    const items = new Set();
    for (const g of catalogue.gifts || []) {
        const at = `gift ${JSON.stringify(g && g.item)}`;
        if (!g || !ITEM.test(g.item || "")) { problems.push(`${at}: item must match ${ITEM}`); continue; }
        if (items.has(g.item)) problems.push(`${at}: listed twice`);
        items.add(g.item);
        const isNew = !known.gifts.includes(g.item);
        for (const field of ["label", "detail"]) {
            if (g[field] !== undefined ? !isText(g[field]) : isNew) problems.push(`${at}: needs ${field}`);
        }
        if (g.image !== undefined ? !isImage(g.image) : isNew) problems.push(`${at}: image must be an assets/ path or https URL`);
        if (g.price !== undefined ? !(Number.isInteger(g.price) && g.price > 0) : isNew) problems.push(`${at}: price must be a positive whole number`);
        if (g.once !== undefined && typeof g.once !== "boolean") problems.push(`${at}: once must be true or false`);
        if (!isNew && g.once !== undefined) problems.push(`${at}: once cannot be changed on a gift that already exists — the ledger keys depend on it`);
        if (g.narration !== undefined ? !isText(g.narration) : isNew) problems.push(`${at}: needs narration (how the character is told what it was handed)`);
        if (isNew && g.once === true && !isText(g.keepsakeNote)) problems.push(`${at}: a keepsake needs keepsakeNote, or it is charged for and forgotten`);
        for (const field of ["giving", "heldBadge", "heldDetail", "keepsakeNote"]) {
            if (g[field] !== undefined && !isText(g[field])) problems.push(`${at}: ${field} must be text`);
        }
    }
    for (const id of catalogue.hiddenCharacters || []) {
        if (!ID.test(id)) problems.push(`hiddenCharacters: ${JSON.stringify(id)} is not an id`);
    }
    for (const item of catalogue.hiddenGifts || []) {
        if (!ITEM.test(item)) problems.push(`hiddenGifts: ${JSON.stringify(item)} is not an item`);
    }
    for (const [group, ids] of Object.entries(catalogue.order || {})) {
        if (!GROUPS.includes(group)) problems.push(`order: unknown group ${JSON.stringify(group)}`);
        else if (!Array.isArray(ids) || !ids.every((id) => ID.test(id))) problems.push(`order.${group}: must be a list of ids`);
    }
    for (const [id, lines] of Object.entries(catalogue.nudges || {})) {
        if (!ID.test(id) || !isTextList(lines)) problems.push(`nudges.${id}: must be a list of lines`);
    }
    for (const [name, value] of Object.entries(catalogue.features || {})) {
        if (typeof value !== "boolean") problems.push(`features.${name}: must be true or false`);
    }
    const app = catalogue.app || {};
    if (app.maintenance !== undefined && typeof app.maintenance !== "boolean") {
        problems.push("app.maintenance: must be true or false");
    }
    if (app.maintenance_message !== undefined && typeof app.maintenance_message !== "string") {
        problems.push("app.maintenance_message: must be text");
    }
    for (const [store, build] of Object.entries(app.min_build || {})) {
        if (!["ios", "android"].includes(store)) problems.push(`app.min_build: unknown store ${JSON.stringify(store)}`);
        else if (!Number.isInteger(build) || build < 0) problems.push(`app.min_build.${store}: must be a whole number, 0 or more`);
    }
    for (const [store, url] of Object.entries(app.update_url || {})) {
        if (!["ios", "android"].includes(store)) problems.push(`app.update_url: unknown store ${JSON.stringify(store)}`);
        else if (url !== "" && !/^https:\/\/(apps\.apple\.com|play\.google\.com)\//.test(url)) {
            problems.push(`app.update_url.${store}: must be an App Store or Google Play https link, or empty`);
        }
    }
    problems.push(...mediaProblems(catalogue.media || {}, catalogue.mediaBase));
    return problems;
}

/// Turns an asset path into something a phone can fetch. The web build
/// publishes Flutter assets under /assets/, so "assets/images/x.jpg" lives at
/// <origin>/assets/assets/images/x.jpg — the doubled segment is Flutter's.
function imageUrl(image, origin) {
    if (!isText(image)) return undefined;
    if (/^https:\/\//.test(image)) return image;
    return `${origin}/assets/${image}`;
}

/// What GET /api/catalogue answers. Personas, prices' server-side notes and
/// narration stay behind: only what a screen draws goes out.
export function publicCatalogue(origin, catalogue = SERVER_CATALOGUE) {
    const characters = (catalogue.characters || [])
        .filter((c) => c && ID.test(c.id || ""))
        .map((c) => {
            const out = { id: c.id };
            for (const field of ["name", "vibe", "desc", "tagline", "image", "color", "group"]) {
                if (c[field] !== undefined) out[field] = c[field];
            }
            if (c.image !== undefined) out.image_url = imageUrl(c.image, origin);
            if (c.profile) {
                out.profile = {
                    age: c.profile.age, tags: c.profile.tags, about: c.profile.about,
                    asks: c.profile.asks, verse: c.profile.verse,
                };
            }
            if (Array.isArray(c.nudges)) out.nudges = c.nudges;
            return out;
        });
    const gifts = (catalogue.gifts || [])
        .filter((g) => g && ITEM.test(g.item || ""))
        .map((g) => {
            const out = { item: g.item };
            for (const field of ["label", "detail", "image", "price", "once", "giving", "heldBadge", "heldDetail"]) {
                if (g[field] !== undefined) out[field] = g[field];
            }
            if (g.image !== undefined) out.image_url = imageUrl(g.image, origin);
            return out;
        });
    return {
        schema: CATALOGUE_SCHEMA,
        characters,
        hidden_characters: [...(catalogue.hiddenCharacters || [])],
        order: { ...(catalogue.order || {}) },
        gifts,
        hidden_gifts: [...(catalogue.hiddenGifts || [])],
        nudges: { ...(catalogue.nudges || {}) },
        features: { ...(catalogue.features || {}) },
        // Who can send photos (media.js), so the app sends "a selfie?" to the
        // model for them rather than answering with the bundled portrait.
        // Only the ids: the items, their `when` lines and the address stay here.
        media_characters: Object.keys(catalogue.media || {}).filter((id) => ID.test(id) && (catalogue.media[id] || []).length),
        app: {
            min_build: { ...((catalogue.app || {}).min_build || {}) },
            update_url: { ...((catalogue.app || {}).update_url || {}) },
            maintenance: (catalogue.app || {}).maintenance === true,
            maintenance_message: typeof (catalogue.app || {}).maintenance_message === "string"
                ? catalogue.app.maintenance_message : "",
        },
    };
}

/// Whether a switch in `features` is on. Anything but exactly true is off.
export function featureOn(name, catalogue = SERVER_CATALOGUE) {
    return !!catalogue.features && catalogue.features[name] === true;
}

/// Share-card details for a character added here, in the shape worker.js's
/// CHARACTER_SHARE_CARDS uses, so a /c/<id> link to them previews properly.
/// Null for anything else, including an image that is not under
/// assets/images/ (the card builds its URL from the file name).
export function catalogueShareCard(characterId, catalogue = SERVER_CATALOGUE) {
    const c = (catalogue.characters || []).find((x) => x && x.id === characterId);
    if (!c || !isText(c.name) || !isText(c.vibe) || !isText(c.desc) || !isText(c.image)) return null;
    const match = /^assets\/images\/([\w.-]+)$/.exec(c.image);
    if (!match) return null;
    return { name: c.name, vibe: c.vibe, desc: c.desc, image: match[1] };
}

/// The persona for a character added here, or null. worker.js asks this
/// after its own CHARACTER_PERSONAS, so a bundled character's persona cannot
/// be replaced from this file by accident.
export function cataloguePersona(characterId, catalogue = SERVER_CATALOGUE) {
    const entry = (catalogue.characters || []).find((c) => c && c.id === characterId);
    const p = entry && entry.persona;
    if (!p || !["name", "title", "systemPrompt", "lore", "style"].every((f) => isText(p[f]))) return null;
    return p;
}

/// The tappable openers of a character added here — what the admin "was this
/// typed?" check needs for characters starters.generated.js has never seen.
export function catalogueStarters(characterId, catalogue = SERVER_CATALOGUE) {
    const entry = (catalogue.characters || []).find((c) => c && c.id === characterId);
    const asks = entry && entry.profile && entry.profile.asks;
    return Array.isArray(asks) ? asks : null;
}
