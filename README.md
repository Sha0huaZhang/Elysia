<div align="center">
    <img src="images/Elysia-icon-1024.png" alt="Logo" width="256" />
    <h1>Elysia</h1>
</div>

# Elysia

The missing graphical interface of Apple Music

**English** · [简体中文](./README.zh-Hans.md)

## Official Website 
[elysia.macwave.org](https://elysia.macwave.org)  (Short link：[e.macwave.org](https://e.macwave.org))     

## Download  

[Click here to Downloads](https://elysia.macwave.org/Downloads)  

## Requirements

- macOS Ventura (13) or later
- Apple Music with a library (Elysia drives the Music app, it does not play audio itself)

## Languages

The interface ships in English and Simplified Chinese, as two independent
packs in `Elysia/en.lproj` and `Elysia/zh-Hans.lproj`. By default it follows the
system language; **Settings → Language** overrides it, which takes effect after
a restart.

## Why Elysia?

**1. A cleaner window.** i. Album artwork fills the left of every song row, so
tracks are easier to pick out. ii. The seldom-used sidebar sections (Radio,
iTunes) and the status columns (Genre, Rating, Plays) are gone.

**2. A tidier layout.** i. The artist sits under the song title, in grey and a
smaller size: easier to scan, and better looking. ii. The playing song's
artwork is outlined in red and its text turns bold red, with the progress and
volume sliders in red as well, so it is obvious at a glance.

**3. What Apple Music does not do.** Drag songs to change their order, and
restore the default order in one click.

## Comparison

**Elysia**

<p align="center">
  <img src="images/compare1.png" alt="Elysia" width="80%" style="max-width: 720px;">
</p>

<p align="center">
  <img src="images/compare2.png" alt="Elysia" width="80%" style="max-width: 720px;">
</p>

**Apple Music**

<p align="center">
  <img src="images/compare3.png" alt="Apple Music" width="80%" style="max-width: 720px;">
</p>

<p align="center">
  <img src="images/compare4.png" alt="Apple Music" width="80%" style="max-width: 720px;">
</p>

## Install

1. Download `Elysia-x.y.z.dmg` from the [Official Website](https://elysia.com/downloads)
   or the [releases page](../../releases).
2. Open the DMG and drag **Elysia** onto the **Applications** shortcut.
3. Launch Elysia from Applications and allow it to control **Music** when macOS asks.

<p align="center">
  <img src="images/install.png" alt="Drag Elysia onto the Applications shortcut" width="60%">
</p>

### If macOS refuses to open it

Released builds are signed but not notarized, which needs a paid Apple Developer
account. Gatekeeper therefore reports the app as coming from an unidentified
developer. Either workaround is fine:

- Right-click (or Control-click) Elysia in Applications, choose **Open**, then
  confirm. macOS remembers the choice.
- Or clear the download quarantine flag:

  ```sh
  xattr -dr com.apple.quarantine /Applications/Elysia.app
  ```

## Usage

**Play / pause** — double-click a song, or use the play/pause button.

**Previous / next** — the buttons at the top, or the F7 / F9 keys.

**Reorder songs** — drag a song between the two songs you want it to sit
between, then let go.

**Change the playback mode** — use the playback-mode button at the top; it
cycles through play in order / repeat the list / repeat one / shuffle.

**Shuffle** is one of those modes: switching to it lays the current list (the
whole library, or the playlist / album / artist you are in) out in a random
order and loops through that order. It is not random on every track: previous /
next and end-of-track follow the same fixed order. That order is kept inside
the app only — the list on screen stays in its normal order. Switch to another
mode to drop the order and go back to the list order; switch to shuffle again
for a new one.

**Change the language or restore the default song order** — open **Settings**
in the sidebar and adjust it there.

**Appearance** — on macOS 26 and later, Elysia's own surfaces (the playback
buttons, the drag card, the search fields, the play button that appears on
hover) use Liquid Glass. On earlier systems they fall back to the frosted-glass
material used before.

**Offline** — songs that have not been downloaded are greyed out and will not
play; clicking one says why.

**Lyrics ⌘L** — opens an Apple Music-style lyrics page for the current song.
Lyrics come from Music.app's local cache first; if that has no entry, Elysia
looks up synchronized lyrics on [LRCLIB](https://lrclib.net) using the song's
title, artist, and duration. Click a lyric line to seek. The page uses the cover
as a blurred background and shows synced scrolling, word highlighting,
translations, and transliterations when available.

**Import lyrics** — use the import or paste button on the lyrics page (or the
empty state) to add an `.lrc` / `.ttml` file or paste the text directly. A
user-imported file always takes priority over Apple Music and LRCLIB. In `.lrc`,
use `[mm:ss.xx][ro:pinyin]` (or `[注音:...]`) for pronunciation and
`[mm:ss.xx][tr:translation]` for a translation. `.ttml` files can use standard
`<translations>` and `<transliterations>` blocks. Plain text without timestamps
is shown directly. Ruby annotations use the Hammurabi-compatible
`[漢字]{かんじ}` syntax and are centered above their base characters by default
for both plain and synced lyrics; kana-only text is left untouched. To use a
reading line underneath the whole lyric line instead, put a standalone
`[ruby:below]` line in the text (`[ruby:above]` switches back).

**Song context menu** — right-click any song to play it, add lyrics (import or
paste), rename it, add it to Elysia playlists, show it in Finder, or remove it
from your Apple Music library. Renaming changes the title in Elysia only; Apple
Music keeps its original title. Removal acts on Apple Music itself and only
runs when you choose it.

**Playlists** are kept inside Elysia. They are never written to Apple Music, and
nothing in Apple Music is changed.

**New playlist ⌘N** — give it a name, tick the songs to include, then press
**Confirm ⌘Enter**.

**Open a playlist** — double-click it, or click the arrow on its row. Inside it
works like **songs**: playing, seeking and the media keys all behave the same.

**Edit its songs ⌘E** — press ⌘E inside the playlist, or right-click it in the
list. Songs it already holds come up already ticked.

**Rename ⌘⇧R** — select the playlist first, or right-click it in the list.

**Delete ⌘D** — select the playlist first, or right-click it. With nothing
selected, ⌘D lists the playlists so you can pick one. Every delete is confirmed
once more before it happens.

**Reordering** — drag the playlists to change their order, and the songs inside
one; dragging to either end of the list scrolls it; a playlist's artwork always
follows its first song.

**Picking several at once** — in the new/edit playlist window, press on a song and
drag up or down to take the whole run.

**Albums** — the sidebar's **Albums** page groups your Apple Music library into
albums, sorted by album title, each with its artwork, artist and song count.

**Open an album** — double-click it, or click the arrow on its row. Its songs
come up in disc and track order, and previous/next follow that order. Album
data is only read; nothing in Apple Music is changed.

**Rename or hide an album ⌘R / ⌘I** — right-click it, or select it and press ⌘R to
rename or ⌘I to hide. Both are kept inside Elysia: the album name in Apple
Music stays as it is, and hiding only takes the album off this page — its
songs stay under **songs**.

**Batch ⌘B** — press **Select** at the top right, tick several albums, then
rename them together (one field per album) or hide them. **Hidden Albums**
restores one, several or all of them.

**New playlist from an album ⌘⇧N** — right-click the album, or select it and press
⌘⇧N. Ticking several with ⌘B converts each into its own playlist, and a
clashing name gets a number appended.

**Artists** — the sidebar's **Artists** page groups your library by artist, sorted
by name, each row with artwork, album count and song count.

**Open an artist** — double-click or click the arrow; previous/next follow that
artist's songs.

**Hide an artist ⌘I** — right-click it, or select it and press ⌘I. The red
**Hidden Artists** button at the top right lists them again: right-click or
press ⌘I to unhide one, or use **Select ⌘B** to unhide several or all.

**About** — at the bottom of the sidebar: the website, GitHub, the licence and the
log.

On first install, or after an update, if the song list is not recognized, refresh
it in **Settings → Library**. If that still does not work, quit Apple Music and
repeat the step above.

## Build from source

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen),
so `Elysia.xcodeproj` is disposable:

```sh
xcodegen generate
open Elysia.xcodeproj
```

To produce a signed, universal (arm64 + x86_64) DMG in `dmg/`:

```sh
Scripts/package-dmg.sh
```

The script picks the first `Apple Development` identity in your keychain; set
`SIGN_IDENTITY` to override it, or to `-` for ad-hoc signing. It deliberately
leaves the hardened runtime off: enabling it would require the
`com.apple.security.automation.apple-events` entitlement to keep controlling
Music, and a personal team cannot notarize anyway.

### Looking at a packaged image

`Scripts/elysiadmgrun` mounts a packaged image and opens it in Finder, which is
the quickest way to check the install experience:

```sh
Scripts/elysiadmgrun              # newest image in dmg/
Scripts/elysiadmgrun path.dmg     # a specific image
Scripts/elysiadmgrun --eject      # eject it again
```

To have it as a command, link it somewhere on your `PATH`:

```sh
ln -s "$PWD/Scripts/elysiadmgrun" ~/.local/bin/elysiadmgrun
```

The app icon is regenerated from a single source image with
`Scripts/generate-appicon.py`, which fills the legacy `Assets.xcassets/AppIcon.appiconset`.
macOS 26 and later read the Icon Composer bundle `Elysia/AppIcon.icon` instead; keep the
same artwork in both places when the icon changes.

UI surfaces use Liquid Glass on macOS 26 and later, and fall back to the previous
material on older systems — the switch lives in `Elysia/GlassStyle.swift`.

## Acknowledgements

Elysia's lyrics feature is built with help from:

- [Takpap/apple-music-lyrics](https://github.com/Takpap/apple-music-lyrics) (MIT):
  adapted code for parsing Apple Music TTML (`AppleTTMLParser.swift`), reading and
  matching the Music.app cache (`AppleMusicCacheLyricsProvider.swift`), lyric data
  models (`LyricsModels.swift`), per-word karaoke rendering
  (`KaraokeRenderer.swift`), and the animated lyrics canvas in
  `LyricsCanvasView.swift` (spring scrolling, 60 fps interpolation, line
  opacity/scale transitions, and per-glyph karaoke layers). Its floating window,
  playback polling, menu bar, and update code were not used.
- [aviwadhwa2003/LyricFever](https://github.com/aviwadhwa2003/LyricFever) (MIT):
  adapted the distance-based per-line blur transition in
  `LyricsCanvasView.swift`. Its scroll view, lyric providers, and Metal
  background were not copied.
- [LRCLIB](https://lrclib.net): online synchronized-lyrics database used as the
  fallback when Apple Music has no cached lyrics (service only, no code borrowed).

The full MIT license text is in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
