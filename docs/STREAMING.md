# Streaming destinations: what each platform's pages say

How to read this file:

- Everything here comes from pages collected for this plan up to 2026-12-24. Nothing was tested with a real account.
- A date in brackets is the date on the page. "undated" means the page shows no date, or its date was not looked up.
- "second-hand" means the statement comes from another company, not from the platform.
- UNCLEAR means the pages contradict each other or say nothing.
- "Our reading" and "our calculation" mark conclusions of this plan. They are not statements of a platform.

## Table

Bitrates are for H.264 video unless noted. Wide = 16:9, tall = 9:16.

| Destination | How the picture is sent | Wide / tall | Highest size, frame rate, bitrate advised | Who may stream | Can a program create and start the broadcast? | Read chat | Write chat | Other platforms at the same time |
|---|---|---|---|---|---|---|---|---|
| **YouTube** | RTMP, RTMPS, HLS, DASH. SRT and WHIP are not on the page (2026-12-04) | Both. By default YouTube crops a tall picture itself. An encoder can send its own tall picture with a second key, chosen by hand in the Live Control Room (undated) | Up to 2160p60. 1080p60 17 Mbps (minimum 6), 1080p30 14, 720p 8. CBR, keyframe 2 s, never over 4 s (undated) | Verified channel, no live restriction in 90 days, age 16+. No follower minimum given for encoders. First activation up to 24 hours (undated) | Yes: create, schedule, title, privacy, picture, start, end (2026-12-03). OAuth. 10,000 quota units a day for all users of the app together. Google review: see below | Yes, by polling or pushed by the server (2026-12-03) | Yes, 20 units per message (2026-12-03) | Own help article explains how. No ban seen (undated) |
| **Twitch** | RTMP; RTMPS addresses in the server list (undated). SRT and WHIP: UNCLEAR, treat as unsupported | Wide. Tall only through "Dual Format", which always requires Enhanced Broadcasting (undated) | 1080p60 6 Mbps, 1080p30 4.5, 720p60 4.5, 720p30 3. CBR, keyframe 2 s (undated). 1080p at 7.5 and 1440p at 9 only through Enhanced Broadcasting (2026-06-17) | Two-factor sign-in with phone number (undated). Age 13+, 16+ in Australia (2026-08-12). No follower minimum stated | Key, title, category: yes, by OAuth, no app review described (undated). No call to go live or end was found | Yes, over WebSocket, no server of one's own (undated) | Yes, 500 characters, 100 per 30 s for the broadcaster (undated) | Allowed with three conditions (terms, 2026-08-12), see below |
| **Kick** | RTMPS address shown as example (2026-10-29). SRT and WHIP not mentioned | Wide. Tall: UNCLEAR, no page found | 1080p60, 1 to 8 Mbps, H.264 only, CBR only, keyframe 2 s, profile Main (undated) | Account in good standing, no follower minimum stated (undated). Age 13+, under 18 with a parent (2026-03-23) | Key, title, category: yes, by OAuth, no review described. Sign-in requires a client secret (undated). No call to go live or end was found | Only by webhook to a public address, so a server is needed (undated) | Yes, 500 characters (undated) | Available. Members of the Partner Program get 50 % of the usual revenue meanwhile (undated) |
| **TikTok** | "Server URL" and "Stream Key" from TikTok (2026-09-29). Protocol name: UNCLEAR | Both accepted, most viewers watch tall (2026-04-09). Both at once documented only inside TikTok's LIVE Studio (2025-02-11) | For LIVE Studio: 1080p30 at 4 Mbps (2026-11-26), up to 1080p60 (2025-02-11). For a stream key: UNCLEAR | Age 18+ (2026-08-25). Followers vary by region; LIVE Studio in most regions 50+ and account 30 days old (2026-11-26). Who receives a key: UNCLEAR | No. No official call for key, title, start or viewers was found (2026-11-30). The user pastes address and key | No public official way | No public official way | No official sentence for or against was found |
| **Facebook** | RTMPS only (2019-11-04) | Wide. Tall: UNCLEAR, two pages of Meta contradict each other | 1080p60 4.5 to 9 Mbps, 1080p30 3 to 6, 720p30 1.5 to 4. Keyframe 2 s. Up to 8 hours (undated) | Account 60 days old and 100 followers for a Page or professional profile (undated, rule since 2024-06-10) | Yes: create, schedule, title, start, end, state of the connection. Only after App Review and business verification; extra contracts may be required (undated) | Yes, by polling or a live event stream (undated) | As a Page, through the general comments call; no rules specific to live given (undated) | No ban in the Live API section (2026-12-01). A linked policy page could not be read |
| **Instagram** | RTMPS only (undated) | Tall only through the API. By hand, wide is shown cropped to tall (2022-11-02) | API: 720x1280, 30 fps, 2.5 to 4 Mbps (undated). 1 hour, or 4 hours for "eligible broadcasters" (undated) | Public account with 1,000 followers (undated). For the API also a business or creator account linked to a Facebook Page (undated) | Yes: title, start, end, viewers. For other people's accounts only after App Review for Advanced Access, plus business and access verification as required (undated) | Yes, by polling or webhook (undated) | Yes, as host (undated) | Meta names multistreaming as an intended use of the API (undated) |
| **Telegram** | RTMP address and key per chat (undated). RTMPS: UNCLEAR | One picture per chat. Tall: UNCLEAR | No limits published (undated) | An admin of the channel or group (undated) | Yes, but only signed in as a Telegram user, not as a bot. Own api_id needed. No review described (undated) | Yes, as a user who has joined; no history (undated) | Yes, as a user, 128 characters (undated) | No rule found |
| **X** | RTMP or RTMPS source with a lasting key (undated) | Wide. Tall: UNCLEAR | Second-hand (2026-09-19): 1080p60 at 12 Mbps, up to 2160p60 at 40, keyframe 3 s. A second X sheet says otherwise | Account allowed to go live. One message reads "requires X Premium or more than 1,000 followers" (undated). Not for private accounts | Yes: start, title, schedule, end (undated). OAuth, no review mentioned. Paid by use; price for these calls not listed | Yes, documented by webhook. Without a server: UNCLEAR | Yes, 140 characters, only while live (undated) | Second-hand only (2026-10-16): splitting one encoder output is described as permitted |
| **Own server** (example: MediaMTX) | RTMP, SRT, WebRTC (undated) | Both, one path for each (undated) | Set by one's own server and line | Whoever the server admits | There is nothing to create. Address and key are entered once | None. The server covers media only (undated) | None | No platform rules |

## The three levels

- **A**: the user signs in; title, start, end and chat are handled in TopPresenter.
- **B**: the user pastes the key; chat is only read, or absent.
- **C**: not possible today.

## What was built (2026-12-24)

| | Picture | Viewers, title | Chat | Questions to the viewers | What the operator enters |
|---|---|---|---|---|---|
| **YouTube** | address and key | yes, also YouTube's opinion of the stream | read, write, delete, silence, shut out; with a key only read | its own polls | id and secret of an OAuth client, or an API key |
| **Twitch** | address and key | yes | read, write, delete, silence, shut out | its own polls for affiliates and partners, otherwise counted in the chat | id of a public app |
| **Kick** | address and key | yes | no: only sent to a server on the internet | no | id and secret of an app |
| **Facebook, Instagram, TikTok, X, Telegram, own server** | address and key | no | no | no | nothing more |

- Chat is asked with `liveChatMessages.list` and not with `streamList`: the open call costs the same each time, and how its answers are cut over HTTP is not described. Every 5 s, 10 s while quiet
- Units of YouTube: reading the chat 5, viewers and state 1 each, writing or deleting 20, shutting out 200, of 10,000 a day for the operator's own project
- While Google lists a project as "Testing", its sign-in ends after seven days
- A question has up to 60 letters and two to four answers of 25: the smaller limits of both platforms. YouTube's poll has no end of its own, the app closes it. Twitch's lasts 15 s to 30 min
- Accounts are the operator's own: the app brings no id, because this repository is public
- Keys, passwords and sign-ins lie in the keychain of the Mac. Without a Developer ID every version of the app is another program to macOS, and after an update it asks once for each of them, when it is used for the first time: "Always Allow"

## What this means for TopPresenter

### YouTube: level A for the wide picture, level B for an own tall picture

The API covers the whole path: create the broadcast, read the key, watch the connection state, go live, end, read and write chat (2026-12-03). Three limits stay.

- **Quota.** All users of TopPresenter share 10,000 units a day (2026-12-03). One chat request costs 5 units. Asking every 5 seconds for 90 minutes costs 5,400 units (our calculation). So the pushed chat (`streamList`, which Google recommends to save quota) is the one to build. More quota comes only after an audit by Google (undated).
- **Google's review.** An app that asks for sensitive scopes and is not verified is limited to 100 new users in total (undated). Whether the YouTube scopes count as sensitive is UNCLEAR.
- **Tall.** No API field for the second key was found. The user must choose it by hand before the start; tall cannot be added later (undated). Ecamm Live instead sends wide and tall as two separate broadcasts (2026-10-22).

### Twitch: level A for the wide picture, level C for the tall picture

Sign-in is documented for desktop apps without a secret and without a server (undated). Key, title, category, chat and moderation are in the API. No call to go live or end was found, so the program would start and end by sending or stopping the picture (our reading). No field for a preview picture or for privacy is documented.

Tall is level C for now. Dual Format needs Enhanced Broadcasting. Twitch names only OBS with plug-ins, Streamlabs, Streamrun, XSplit and Meld. Whether a new program may use it is UNCLEAR. The Swift library in ENGINE.md does not implement the multitrack sending it needs.

### Kick: level B without a server, level A only with a small server of our own

- The API gives the key, sets title and category, and sends chat (undated).
- Sign-in also requires a client secret. A secret inside an app that is handed out is not a secret, so in practice this step needs a server.
- Chat can be read officially only by webhook. Kick must reach a public internet address; no WebSocket is documented (undated).
- Without a server, the user pastes address and key. Kick's own chat page can be shown in a web view, but it gives no data to merge (undated).
- Title and category must be set before going live (undated). No call to go live or end was found.
- Kick tells Mac users to choose the x264 software encoder to get CBR (undated). Whether Apple's hardware encoder is accepted is UNCLEAR.

### TikTok: level B for accounts that have a key, level C for all others

- TikTok's list of scopes has none for key, start, title, viewers or chat (undated, read 2026-12-24). No LIVE event exists in the webhook list (2026-11-30).
- The user sets title and cover on TikTok's web page and pastes address and key. TopPresenter can show no TikTok chat and no viewer number.
- Being able to go live in the TikTok app does not guarantee a key. This is second-hand from Restream, which also reports that TikTok has asked for at least 50 % gaming content since 2025-07-07. That rule concerns access through Restream's connection. No TikTok page read states who gets a key.
- For a church this is the least certain destination. TopPresenter must not promise it.

### Facebook: level B first, level A after Meta's review

- By hand, the user copies a key from Live Producer. That key is valid only for the current stream (undated).
- By API, title, schedule (up to 7 days ahead), start, end, connection state and comments are documented (undated).
- The Live Video API is available only after App Review and business verification of the maker of the app. How long that takes is not stated.
- Reading comments is documented as polling or as a live event stream, without a server of our own. Which permission the event stream needs is UNCLEAR. Writing needs a Page token from someone with the MODERATE task, or the permission `pages_manage_engagement` (undated).
- **A stream of slides alone is a problem.** Meta forbids static or looping images in live video (policy 2026-12-01). A Facebook output needs a moving camera picture in it (our reading).

### Instagram: level B first, level A after Meta's review

- An official Live API exists. It creates, starts and ends the broadcast, gives a new key each time, and handles comments (undated).
- With Standard Access it covers only accounts that have a role on the app. That covers our own tests, not users (our reading).
- The picture is 720x1280 tall. Wide is not possible through the API, so Instagram needs the tall canvas.
- A broadcast lasts 1 hour. Only "eligible broadcasters" get 4 hours; who they are is not stated. A longer service can be cut off.
- By hand, the user opens Live Producer on instagram.com, copies a new key each time, and ends the live there first (undated).
- No schedule, picture, category or privacy setting exists in the API. Only a practice mode is offered.

### Telegram: level B first, level A possible later

- The key belongs to the chat and stays the same until an admin replaces it (undated). It can be pasted once and kept.
- With level B the user still starts the live stream in Telegram by hand.
- Level A needs a sign-in with the user's own Telegram account, through Telegram's library TDLib or its protocol MTProto. A bot token is not enough for the key or for the chat.
- Chat messages have at most 128 characters and are shown for 10 seconds. Missed messages cannot be fetched later (undated).
- Telegram recommends software encoding (x264) for better quality (undated). It says nothing about Apple's hardware encoder.
- Conditions of the API: own api_id, tell users that the API is used, use the name "Telegram" only after "Unofficial", and support sponsored messages if channel content is shown (undated). Whether reading live chat alone triggers this duty is UNCLEAR.
- Only one program can send into a chat at a time. So wide and tall together are not possible in one chat.

### X: level A, but reading the chat is open

- The API covers source, key, title, schedule, start, end, writing chat and moderation (undated).
- Build only the new routes. The old ones return 404 from 2027-01-01 (2026-11-05).
- A started broadcast is public at once, even before the picture arrives. It ends if no picture comes within 5 minutes (undated). So the picture should be sent first (our reading).
- The chat guide shows only a webhook, which needs a server. X also has a lasting HTTP stream for events, but the guide does not say that chat arrives there. Without it, X has no chat reading in the program.
- The price is UNCLEAR. X charges by use and does not list these calls.
- Sources are received only in two regions of the USA; Europe is served from there (undated).

### Own server: level B, without chat

The user enters an address and a key, or an SRT address with a stream ID. There is no title and no chat. The number and shape of the pictures are free: one path for wide, one for tall. MediaMTX lists users with rights per path, recording, and forwarding to other servers (undated). ENGINE.md says when this makes sense.

## Rules that shape the picture itself

- **Twitch** forbids merged chat from other platforms on the Twitch picture, and links, QR codes or calls to watch elsewhere (terms 2026-08-12, guidelines undated). The Twitch experience must not be worse than elsewhere. Merged chat for the operator's own use is allowed. A blog reports that Twitch no longer enforces the chat rule; it is second-hand and the written terms are unchanged.
- **TikTok** asks creators not to show QR codes or information from other platforms (2026-11-26). A QR code for giving must not be in the TikTok picture.
- **Facebook** forbids static and looping images. Recorded music must stay under 30 minutes in total, have a visual part, and have the rights holder's approval (undated).
- **YouTube** asks apps to mark YouTube content as such, item by item, and not to treat it worse than others (2026-11-06). A merged chat must show the source of each message.
- **YouTube**: 13 to 15 year olds shown without a visible adult can cost the stream its live chat (undated). This matters for children in a service.

Result: each destination needs its own choice of layers. If Twitch or TikTok is among them, one picture for all breaks a written rule as soon as merged chat is on it. A QR code for giving breaks TikTok's.

## Open questions to test with a real account

1. YouTube: is H.265 over RTMPS accepted? Two official pages disagree. Use a private stream.
2. YouTube: does a second broadcast with a 9:16 picture, created by API, appear as tall? Can the second key for one shared broadcast be set by API?
3. YouTube: does the Google Cloud Console list the scopes `youtube` and `youtube.force-ssl` as sensitive?
4. YouTube: how many quota units does one service cost with the pushed chat?
5. Twitch: does the broadcast begin and end only with the picture? Use `?bandwidthtest=true` first, which the page describes as a test without going live.
6. Twitch: will Twitch admit a new program to Enhanced Broadcasting? Ask Twitch. Does Dual Format from a Mac need Twitch's own transcoding? Its page contradicts itself.
7. Kick: is Apple's hardware encoder with constant bitrate accepted?
8. Kick: what happens with a 9:16 picture? Does the key need the scope `streamkey:read`?
9. TikTok: does the church's account show "Server URL" and "Stream Key" on the web page? In which country, with how many followers?
10. TikTok: which protocol does the address use, and which bitrate and keyframe interval are accepted?
11. Facebook: how is a 9:16 picture shown? Can one Page carry a wide and a tall broadcast at once?
12. Facebook: which permission does the live comment stream need? Which field gives the number of viewers?
13. Facebook and Instagram: what does Meta ask for in App Review and business verification, and does it ask for extra contracts?
14. Instagram: does the account get 1 hour or 4 hours? Is a wide picture still accepted by hand?
15. Telegram: is the address RTMP or RTMPS, and which size, bitrate and shape are accepted?
16. X: does chat arrive over the lasting HTTP stream? What does one broadcast cost?
17. X: what are the "additional sources, one per video format"? Two X pages contradict each other.
18. All: is the sound level changed during a live stream? No platform page read says so.
19. All: how long may the picture be missing before the broadcast ends? Known only for Instagram (INTERRUPTED after about 30 s) and X (5 minutes at the start). YouTube's auto-stop acts after about one minute.

## Where to look again

Pages change. These are the entry points that were read; check them before building.

- YouTube: developers.google.com/youtube/v3/live/docs/liveBroadcasts and support.google.com/youtube/answer/2474026
- Twitch: dev.twitch.tv/docs/chat/authenticating and legal.twitch.com/en/legal/terms-of-service
- Kick: docs.kick.com/changelog.md and docs.kick.com/events/introduction.md
- TikTok: developers.tiktok.com/doc/tiktok-api-scopes
- Facebook: developers.facebook.com/documentation/live-video-api.md and developers.facebook.com/devpolicy
- Instagram: developers.facebook.com/documentation/instagram-platform/live-api.md
- Telegram: core.telegram.org/api/group-calls and core.telegram.org/api/terms
- X: docs.x.com/livestream-api/introduction.md and docs.x.com/changelog.md
- MediaMTX: raw.githubusercontent.com/bluenviron/mediamtx/main/README.md
