# Changelog

All notable changes to Stitchy. Dates are in UTC.

## 1.4.0 (2026-12-25)

### Added
- Swipe sideways with two fingers to move between the island's pages.
- **Shelf:** click files to pick them; the buttons underneath act on your picks.
- **Files:** files show as themselves, without cards: pictures in their own shape, documents as pages. Quick Look, Rename,
  and one handle that drags every file out together. The buttons underneath follow the files: Cut Out for pictures, Unzip
  for archives, Shrink for images, PDFs and videos.
- **Clipboard:** point at a copy to see all of it, click to copy it, or drag it out. Copy a color as HEX, RGB or HSL, and
  text in another case or on one line.
- **Tools:** larger calculator keys; Developer tools as tiles, with the right one picked when you paste; Translate shows both
  languages side by side, translates as you type and can swap them.
- **Notes:** Markdown is styled as you type, lists continue on Return, boxes tick with a click, and buttons add checklists,
  lists, headings and bold. An unfinished new note is kept when the island closes.
- **Launcher:** an icon grid of your apps and actions, with arrow keys in every direction.
- **Timer:** turn the dial to set minutes.
- **Stopwatch:** a sweeping dial, and laps as bars that mark the fastest and slowest.
- **Focus:** the whole cycle as a timeline, focus time for the week, and length buttons in the ring.
  Focus is white everywhere instead of red.
- **Music page:** a simpler layout. A thick position bar with the times beside it, larger playback buttons, and the lyrics
  line below. The button on the right opens volume and speakers; shuffle and repeat are on the Up Next page. Point at the
  cover for the floating player.
- **Floating player:** a new look. The cover fills the player and melts into its colors, with lyrics,
  Playing Next, the artist and the sound output one click away. Swipe with two fingers to skip.
- **Storage:** the disk as one bar, with Clean Up, Big Files and Apps as pages of their own.
- **Home editor:** choose and arrange widgets in one place. The board sits above a gallery of live previews
  with search. Click to add or remove, or drag a widget to the exact spot; drag it off the
  board to remove it, or onto another widget to swap when Home is full.
- **AI:** redesigned as one page. The session at work sits on top with its steps as a row of icons, and rings
  below show what's left of your Claude and Codex plans. Click any part to open it.
- **AI:** follows 16 agents: Claude Code, Codex, Cursor, Antigravity, OpenCode, Gemini CLI, Copilot CLI,
  Factory Droid, Goose, Cline, Kiro, Qwen Code, Devin, Grok, Pi and Hermes.
- **AI:** reply to an agent that has finished, and start new tasks: pick the agent, the project and whether it may
  edit files. Stitchy runs the agent's own command-line tool and never turns its permission checks off.
- **Mascots** act out what an agent does. Clawd types, thinks, dances, meditates and more, with the animations in your
  own Claude app; Codey dances, somersaults, reads, searches with a
  magnifying glass, takes coffee breaks and ends up tangled in cables when something fails; other agents get a small robot in their color. It snows on them in winter.
- **Weather:** an animated sky, and hovering an hour shows its conditions.
- **Calculator:** x², x³, 1/x and 10ˣ; the scientific keys open beside the number pad.

### Changed
- Alerts look like the iPhone's: a slim pill for volume, brightness, charging, AirPods, Bluetooth, Do Not Disturb, mute and AirDrop, and a tall
  card for low battery (with its pulse), calls (with Decline and Accept), timers, events and files. Low battery also warns at
  1%, and clicking it opens the Low Power Mode setting.
- The island's accent is white instead of blue. Blue stays as a tint you can pick for the island or a widget.
- **Timer** has the same tab bar as Tools and Files.
- Opening lyrics or the queue in the floating player no longer makes it jump or draws text over its buttons.
- Pages blur, slide and resize as one movement, and their contents arrive one after another.
- **Activity** shows live work (agents, downloads, timers) above recent events you can dismiss.
- Home widgets are shorter, so the open island covers less of the screen.
- Home widgets fill their space at the same size: larger text, thicker bars and rings, less empty room. The music widgets have
  the Music page's thick bar, which you can drag, and its big buttons; the larger ones add Up Next and speakers.
- **Developer** tools are a list instead of a menu.
- Extensions show a placeholder while loading and offer Try Again when they fail.
- The small Weather widget no longer cuts off its first and last lines.
- New app icon: a soft white character shading its eyes on a dark charcoal tile
  with a navy rim, with an animated SVG version where it looks around and hops. The Christmas and Halloween editions
  are gone.

## 1.3.0 (2026-12-03)

### Added
- **Stitchy Store** in Settings › Store: browse, search and install extensions from
  [heystitchy/stitchy-store](https://github.com/heystitchy/stitchy-store), with update
  offers. Downloads are checked against the catalog's size, SHA-256 and supported
  Stitchy versions before import, and arrive switched off. Submit an Extension prepares
  a pull request (GitHub sign-in needs an OAuth App client ID at build time).
- **Redesigned Settings:** sidebar with search, grouped panes and spring animations that
  respect Reduce Motion.
- **CI/CD:** GitHub Actions for tests and builds on every push and pull request, nightly
  development DMGs as Actions artifacts, and tag-driven releases with DMG, SHA-256 and
  generated notes. Builds are unsigned; Developer ID signing and notarization are ready
  to enable with secrets. `Scripts/make-dmg.sh` packages DMGs locally.
- **Extensions:** a visual, no-code creator for your own island tabs.
  - Data from JSON APIs and RSS/Atom/XML feeds, up to 12 extra APIs per extension
    that can use values from earlier responses (`$name` bindings, `{path}` in query
    values and URL path segments, `{@now|date-7}` dates).
  - 15 components, drag-and-drop editor with layers, live preview and inspector.
  - Merged lists (several sources, newest first, duplicates removed, `@source`
    labels), clickable components, fallback paths (`a ?? b`), relative dates,
    line limits, missing fields hide themselves.
  - Automations: WHEN data refreshes / IF conditions / THEN island alert or
    notification, edge-triggered with cooldowns.
  - Import and export as `.stitchyext`, never including tokens or secrets;
    imports arrive disabled.
  - Custom icons: about 100 symbols, a drawn rocket, or your own image.
- One-click **Do Not Disturb** using the system shortcut (⌃⌥⌘D) after you agree.
- New app icon: a snow-capped glass island with two eyes on a navy Liquid Glass tile,
  with animated versions and Christmas and Halloween editions.
- The menu bar icon is now the Stitchy mark (island, eyes and snow) instead of a plain capsule.
- Documentation set and the GPL-3.0-or-later license.

## 2026-11-25

- Full-screen **lock screen music**: full-bleed high-resolution album art fitted to
  its shape, larger player, frosted lyrics panel on the right with animated line
  changes, Esc to hide the player.
- Face ID-style Touch ID card in the island.
- Activity side bubbles, a nicer coding-agent activity with app icons and a
  loading ring, richer live activities, battery colours.
- Phases A–G: system monitor, Keep Awake durations, shelf reorder/resize, Tools page
  (calculator, developer tools, window snapping, GPU stats), OCR and background
  removal, Xcode and coding-agent monitors, PDF merge and media compression, Finder
  Services, Markdown notes and checklists, translate, break reminders, annotation,
  Camera Mirror, dictation, notification de-duplication, permissions overview,
  and a redesign of every island page.
- Removed Face Unlock.

## 2026-11-23

- Island attached to the top edge, activity system with priorities, lock screen
  island, Calls & Messages, Weather tab, Up Next, music player redesign with
  lyrics, clipboard pins and smart actions.
- First version: a native Dynamic Island for notchless Macs.
