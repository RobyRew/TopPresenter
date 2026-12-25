# TopPresenter: the master plan

What TopPresenter is to become, in which order, and what each step needs before it begins. How it looks and
behaves is in [DESIGN.md](DESIGN.md). What the platforms allow is in [STREAMING.md](STREAMING.md), how the engine
is to be built in [ENGINE.md](ENGINE.md), and what other programs do in [OTHERS.md](OTHERS.md).

This is a plan. The table of the phases says for each what is built. What is not built has no button in the app.

## In one paragraph

One person runs a service from one window. Songs, verses, pictures, videos and presentations become slides.
What is on the screen is red, what comes next is blue, and one large button brings the next one. The same
position in the service drives every screen: words in the hall, words with chords on the stage, a line at the
bottom of the stream. Later the same slides, together with cameras and sound, go out to several platforms at
once, wide and tall, with one chat window for whoever answers.

## The words

The whole app uses these words and no others. A thing that is made once can be used everywhere.

| Word | What it is | Today |
|---|---|---|
| **Content** | A song, verses, a picture, a video, a presentation, a text. Later a camera, a sound, a web page, a countdown, a chat message | The library |
| **Slide** | One step of a content. A video or a camera has one | `Cue` |
| **Layer** | A box on the picture: where its content comes from, its place, its style, how it comes and goes | The boxes of a look |
| **Look** | Layers arranged for one kind of content | A theme's layout for a presenter |
| **Scene** | Layers, looks and whether there are words, put on a screen with one click | `OutputScene` |
| **Element** | A layer saved under a name. Screens and scenes that use it are linked: a change is made once | `Layer` |
| **Screen** | An output: Room, Stage, Foyer, Stream, Recording. It has a format, a look, and what it follows | `OutputScreen` |
| **Destination** | A platform or a server that receives a screen: YouTube, Twitch, an address of one's own | `StreamDestination` |
| **Service** | The order of a gathering: items with their slides | `ServiceSchedule` |

Three rules hold for all of them.

1. **A look and a scene are the same thing** and have one editor. A look is a scene without cameras.
2. **Linked or independent, and it says so.** A copy is independent. An element is linked, and wherever it is
   shown a sign says so, with "Make independent" beside it. Nothing changes the live picture behind one's back.
3. **Next, then shown.** A change of look, scene, words or arrangement is drawn at once in every small picture,
   and people see it with the next Show. Only Back, Show, Black, Hide text and Freeze act on the screen.

## One picture in several formats

A layer has a place for each format: wide 16:9, tall 9:16, later square. Tall follows wide until a value is
changed in tall; that value then has a sign, and one click gives it back. The app lays tall out by itself: the
camera above, the words below, larger letters and fewer lines on a slide. It is not a cut-out of the wide picture.

## Screens that belong together

- The service has **one position**. Every linked screen draws that position with its own look: words in the Room,
  words with chords and the next line on the Stage, a lower third on the Stream.
- A screen can be **set free**: the Foyer runs announcements by itself while the Room sings. A free screen says
  so on its tile, with "Link again" beside it.
- Black, Hide text and Freeze act on the Room and on what follows it. In the menu of a tile they act on that
  screen alone. A setting per screen says what it does on Black: go black too, or show the look without words
  (a stage that loses its chords in the middle of a song is no help).
- **The table of looks**: one row for each kind of content, one column for each screen, a look in each cell. It is
  the one place that answers "what is where".

## Streaming

One stream picture is made for each format, and as many destinations as wanted share it. Each destination has its
own state (grey: not set up, green: ready, red: on air, yellow: trying again), its own connection, and its own
layers. If one fails, the others go on.

### What each platform allows

Read from the platforms' own pages up to 2026-12-24. Nothing has been tried with a real account.
**A**: sign in once, and title, start, end and chat are done in the app. **B**: the key is pasted, the rest is done
on the platform's page. **C**: not possible today.

| Destination | Wide | Tall | Chat in the app | What stands in the way |
|---|---|---|---|---|
| YouTube | A | B, second key by hand | Read and write | All users of the app share 10,000 units a day; more only after an audit by Google |
| Twitch | A | C | Read and write | Its terms forbid the chat of other platforms on its picture |
| X | A | unclear | Write; reading is open | Charged by use, the price is not published |
| Facebook | B, then A | unclear | After the review | App Review and business verification by Meta; account of 60 days with 100 followers; a picture that does not move is forbidden |
| Instagram | not possible | B, then A | After the review | As Facebook, and 1,000 followers; one hour for most accounts |
| Kick | B | unclear | Only with a server of ours | Its sign-in needs a secret, its chat a public address |
| Telegram | B, then A | unclear | Later | Needs the user's own Telegram sign-in |
| TikTok | B, with a key | B, with a key | Not possible | No official way for title, start or chat. Who gets a key is TikTok's decision |
| Own server | B | B | None | Nothing: address and key |

So "every platform" is possible for **sending**, as far as the account has a key. "Everything inside the app" is
possible today for YouTube and Twitch, partly for X, later for Facebook and Instagram, and not for TikTok. The app says this at each
destination before anything is set up, instead of letting somebody find out on a Sunday morning.

### Rules the app keeps by itself

- Merged chat is never drawn on the picture for Twitch.
- Where TikTok is set up the app says that it allows no QR codes and no names of other platforms. What the operator writes on a slide it cannot check.
- Beside Facebook and Instagram it says that slides alone are not enough while the picture has no camera.
- "Go live" stays grey while something is missing, and says what. It asks before it starts and before it ends.
- The app says how much upload the destinations need together. It does not measure the line.

## Phases

Each phase is of use by itself, and is released by itself. The next one starts when the column on the right holds.

| | What it brings | Built | Before the next one |
|---|---|---|---|
| **0** | The new design on everything the released version can do | Yes | Each capability of the released version is found in the new one, or named as given up with the reason ([FEATURES.md](FEATURES.md)). One hour of ordinary use on the real library without a freeze over 250 ms |
| **1** | Several screens: Room, Stage, Foyer. Linked, or with a content of their own. The table of looks. Notes for the stage | Yes, except notes for the stage | Two projectors and one hour: no slide is late on one of them; a screen that is unplugged and put back finds its place |
| **2** | Scenes, layers and elements in one editor. Cameras, and pictures over them. Tall beside wide | Layers, scenes, cameras with saved places, tall beside wide. Not built: one editor for looks and scenes, a place of its own for a layer in the tall picture | A song with a camera behind it runs at 60 pictures a second on a base M1, with the operator window open |
| **3** | Recording, and one destination: YouTube or an address of one's own | Yes | A stream of two hours; the line is cut for 30 seconds and the stream comes back by itself; the recording has no gap |
| **4** | Several destinations at once, wide and tall | Yes, any number of destinations, by address and key | Four destinations for two hours, one of them cut off on purpose: the other three do not notice |
| **5** | One chat for all, with a second person who lets messages through. The sound mixer, with a mix of its own for the stream | The mixer; the chat of YouTube and Twitch with answers and questions; viewers and title of Kick. Facebook, Instagram, TikTok, X and Telegram do not let other programs in. Not built: a second person who lets messages through | A muted stream is seen within five seconds; no message is shown without its source |
| **6** | PowerPoint and Keynote files played as they are: steps, notes, a clock | PowerPoint: played as it is, made into slides, or taken as a song. Not built: movement and transitions, films and sound in the file, charts, vector drawings of Windows; Keynote only by way of PDF | The 9,523 files of the real library open; a list of what looks different |
| **7** | Remote control from a phone and from a Stream Deck; automatic actions on the items of a service | No | A lost connection never changes the screen |

The order follows what is needed most and what the next step rests on: without several screens there is no stream
picture, without layers no camera under the words, without one steady destination no four.

PowerPoint stands in phase 6 because a full player is a large piece of work. Until then its text can be imported as
songs, and a file saved as PDF is shown page by page. If it is wanted sooner it can go before phase 3: it does not
rest on streaming.

## What the app must be able to do for this, and can do already

- `Cues` holds one position, what is next, and what is live. Several screens read from it.
- `PresentationManager.look(…)` gives the layers of a kind of content. It gets a parameter: for which screen, in
  which format.
- A layer's place is a part of the screen (0 to 1), not points. A second format is a second set of places.
- The service file has a version. Three fields are to be added when they are needed: look, scene, screens. A file without them
  reads as today.

## What will need a decision

1. **A server of ours.** Kick's sign-in and chat need one, perhaps X's chat too. Someone has to run it and pay for
   it. Without it Kick stays at level B.
2. **Meta's review.** It needs a verified business. How long it takes is not published.
3. **Google's quota.** 10,000 units a day are enough for tests and few churches. An audit has to be asked for early.
4. **A relay.** With three or more destinations each week and a slow line, one picture to a server that hands it on
   is better than four from the Mac. A server of one's own (MediaMTX) or a paid one.
5. **NDI.** Its licence and an open source app do not go together easily. Later, with the library the user installs.

## What users of other programs would miss most

In the order we think right; no numbers exist for it. The phase that brings it is behind each.

1. A table of looks and screens (1)
2. Stage screens with their own arrangement: words, chords, the next line, a clock, messages (1)
3. A second presentation that runs by itself (1)
4. Actions on a slide, and one button to take away each layer (2, 7)
5. Several destinations, with a state and an end for each (4)
6. A tall picture with an arrangement of its own (2, 4)
7. A recording beside the stream (3)
8. A mixer with meters and a mix for the stream (5)
9. Cameras with saved positions (2, 7)
10. One chat, with a message on the picture by a click (5)

## Questions that only a real account can answer

They are listed with their platform at the end of [STREAMING.md](STREAMING.md). The first four to try: whether a
second YouTube broadcast in 9:16 counts as tall; whether Kick accepts the constant bitrate of Apple's encoder;
whether the church's TikTok account shows a key; which permission Facebook's comment stream needs.
