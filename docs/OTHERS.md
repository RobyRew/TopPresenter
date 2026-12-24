# What other programs do, and what TopPresenter should learn from it

Basis: makers' manuals, forums and reviews collected up to 2026-12-24. The pages were read in paraphrase, so check labels on the page before copying them. "Not found" means not on a page read; the program may still have it. How often a complaint occurs is not known: only single threads and small review counts were found.

## Overview

| Program | Looks and scenes | Layers | Other content per screen | Several destinations | Tall | Chat | Sound | Cameras |
|---|---|---|---|---|---|---|---|---|
| ProPresenter | Looks: layers by screens, unlimited presets | 8 fixed | Theme per screen, separate stage layouts | One RTMP address; more through Resi or a relay | Not found | Not found | Channel routing | One video layer, control not found |
| OBS Studio | Scenes, Studio Mode | Order of the list | Projectors | Plug-in (Aitum); plain OBS not found | Plug-in (Aitum Vertical) | Not read | Fader and meter per source | As sources |
| Ecamm Live | Scenes, saved automatically | Three overlay groups: all scenes, this scene, background | Each display picks its output | Up to 10 | Dual Mode | One window, 7 sources | Per channel, mutes saved in the scene | Placeholders with PTZ presets |
| vMix | Inputs, Preview and Program | 10 per input | Outputs 1 to 4, up to 15 extra mixes | Up to 5 (another page says 3) | One 3412x1920 canvas with a tall part | Separate companion program | Master plus buses A to G | PTZ position saved as an input |
| mimoLive | Layer sets | One stack with variants | Several outputs from one stack (7.0 beta) | Any number | Same (7.0 beta) | One comments window | Linked or independent mixes | PTZ in the multiview |
| FreeShow | Output styles | Background, slide, overlays | Style per output, stage pages in any browser | Own RTMP in release notes; manual says use OBS | Aspect ratio per style | From platforms: not found | Multi-channel routing | Not found |
| EasyWorship | Preview, then Live | Not found | Main, Alternate with a second theme, Foldback | Not found | Not found | Not found | Not found | Not found |
| Streamlabs | Dual Output | Shared sources, on or off per canvas | Not found | Each platform gets wide or tall | Yes | Not found | Not found | Not found |

Also read in part: Wirecast (five main layers plus layers inside a shot) and Resolume (one column starts a clip on every layer).

## Point by point

### Looks and scenes
- **Best seen:** ProPresenter's Looks. One table: a row per layer, a column per screen, a theme per screen. A look goes live by click, slide action, menu or macro.
- **Take over:** the table and the unlimited presets. From mimoLive: a scene stores for each layer "leave alone, on, off", and its mark shows when the real state matches.
- **Avoid, do better:** in OBS a duplicated scene shares its sources, so editing the copy changed the live picture (2021). In TopPresenter a copy must be independent, or say clearly that it is linked. Label Preview and Live in words and colour; an OBS trainer of volunteers asked for this (2017).

### Layers
- **Best seen:** ProPresenter's fixed order with one clear button per layer in the same order. A reviewer praises that the buttons light up while a layer is active.
- **Take over:** fixed roles for a service (message, prop, announcement, slide, media, camera), a list of what is on now, and one "clear all" that cannot be edited away. ProPresenter's article names that trap.
- **Avoid, do better:** in vMix, new users switch on an overlay by accident and then cannot change the picture (2017, 2018). TopPresenter should show any layer that covers the others, and offer one click to remove it.

### Linked screens with other content (lyrics here, chords there)
- **Best seen:** ProPresenter's stage layouts: a free canvas per stage screen with current and next slide, chords, notes, timers and messages. FreeShow opens a stage page in the browser of any device.
- **Take over:** one song position drives all screens, and each screen chooses its own layout. A lower third for the stream is the same slide with another theme.
- **Avoid, do better:** in EasyWorship, Logo, Black and Clear act on both outputs, and added elements appear only on Main (2021). In ProPresenter a stage layout stays until something changes it. In TopPresenter, clear must act per screen, and a screen that leaves the link must show it.

### Several destinations at once
- **Best seen:** Ecamm Live: tick destinations, one common title, options per platform, an upload indicator, and a start button that stays off while something is missing. One destination can be ended while the rest go on.
- **Take over:** all of that, plus vMix's rule: if one stream fails, only that one stops. From mimoLive: grey = not set up, green = ready, red = live.
- **Avoid, do better:** Aitum's multistream reviews name many clicks to go live and extra destinations that ignore the main button (2024). vMix needs a restart by hand; TopPresenter should try again by itself. Ask before start and before stop. OBS users report streams that began by hotkey or timer.

### Tall format
- **Best seen:** Ecamm's Dual Mode (2026-10-22): two canvases side by side, a layout for each in every scene, videos and countdowns in step on both, a guide for areas covered by the platform.
- **Take over:** mimoLive's lock: tall follows wide until a value is changed in tall. Two recordings, one for each format.
- **Avoid, do better:** a simple crop. Ecamm advises an own layout with larger text, one speaker and fewer graphics. For worship: larger lyrics with fewer lines, camera above, text below, laid out by the program (our judgement). In Aitum Vertical, overlays of the wide side cannot be linked to the tall side (review).

### One chat for all
- **Best seen:** Ecamm's single window for Facebook, Instagram, YouTube, Twitch, Amazon Live, X and Restream, with search and favourites. A comment goes on the picture by dragging.
- **Take over:** newest first, source shown on each message, favourites. From vMix Social: a helper approves messages in a browser, also on a phone, before they appear.
- **Avoid, do better:** Twitch forbids merged chat on its picture and TikTok asks for no information from other platforms (see STREAMING.md). TopPresenter should block such a layer per destination by itself. None of the lists read names TikTok chat; do not promise it.

### Sound
- **Best seen:** vMix's buses, where each input is sent to chosen mixes, with solo on headphones. OBS gives clear level zones and a 20-second peak mark (2026-04-03).
- **Take over:** a meter, fader, mute and delay per input; one mix for the room and one for the stream.
- **Avoid, do better:** mimoLive's manual warns that muting a shared mix can silence the stream too. Ecamm names "being muted without noticing" among the most common failures; its warning for this was withdrawn because of sound-device issues (2026-11-20). Show a large mark when the stream mix is silent, and never stop the stream for it.

### Cameras
- **Best seen:** Ecamm's placeholders "Camera A, Camera B". A camera is swapped once for all scenes, a default camera fills in, and each placeholder can hold a PTZ preset.
- **Take over:** placeholders and presets per scene. From vMix: a saved PTZ position appears as its own camera. A multiview with red for live and yellow for preview.
- **Avoid, do better:** moving a PTZ camera while it is on air. TopPresenter should warn, or move it only while another camera is live. (Our judgement.)

## The ten features users of those programs would miss most

This order is our judgement. No statistics were found.

1. A table of looks: which layer and which theme on which screen (ProPresenter, FreeShow).
2. Stage screens with their own layout: lyrics, chords, next slide, timers, messages (ProPresenter, FreeShow).
3. A second presentation that runs by itself, for the lobby or announcements (ProPresenter).
4. Macros on a slide, and clear buttons per layer (ProPresenter).
5. Several destinations with one title, a state for each, and an end for each (Ecamm, vMix, mimoLive).
6. A tall canvas with its own layout, linked to the wide scene (Ecamm, mimoLive, Aitum, Streamlabs).
7. Local recording beside the stream, for both formats (Ecamm; vMix also records each camera).
8. A mixer with meters and a separate stream mix (vMix, mimoLive, OBS).
9. Cameras as switchable sources with PTZ presets (Ecamm, vMix), and NDI out (ProPresenter, vMix, mimoLive, Ecamm).
10. One chat window with comments put on the picture (Ecamm, mimoLive, vMix Social).

Just outside the ten: a lock against accidental clicks (vMix, FreeShow), a multiview, warnings before the service for missing media or cut text (ProPresenter), and a virtual camera (mimoLive, Ecamm).
