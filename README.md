<img src=".github/assets/EdgeMark.svg" alt="EdgeMark" width="128" align="left" />

<b><font>EdgeMark</font></b>

 A native macOS side-panel Markdown notes app. Always one edge away.

<br clear="all" />

<p align="center">
  <b>English</b> · <a href="README-zh-Hans.md">简体中文</a> · <a href="README-hi.md">हिन्दी</a> · <a href="README-ES.md">Español</a> · <a href="README-de.md">Deutsch</a>
</p>

<p align="center">
  <a href="https://github.com/Ender-Wang/EdgeMark/releases"><img src="https://img.shields.io/github/v/release/Ender-Wang/EdgeMark?label=Latest%20Release&color=green" alt="Latest Release" /></a>
  <a href="https://github.com/Ender-Wang/EdgeMark/releases"><img src="https://img.shields.io/github/downloads/Ender-Wang/EdgeMark/total?color=green" alt="Total Downloads" /></a>
  <br />
  <img src="https://img.shields.io/badge/Swift-6.2-orange?logo=swift" alt="Swift" />
  <img src="https://img.shields.io/badge/macOS-15.7+-black?logo=apple" alt="macOS" />
  <a href="LICENSE"><img src="https://img.shields.io/github/license/Ender-Wang/EdgeMark?color=blue" alt="License" /></a>
</p>

**Why EdgeMark exists:** [SideNotes](https://www.apptorium.com/sidenotes) nailed the interaction — a notes panel that slides in from the screen edge, always one gesture away. But it's closed-source and paid, with no way to contribute, customize, or verify what it does with your data.

EdgeMark is the open-source alternative: **lightweight, Markdown-first**, and yours to inspect, modify, and extend. Your notes are plain `.md` files on disk — open them in any editor, sync with any service, back them up however you want.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/screenshot-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset=".github/assets/screenshot-light.png" />
    <img alt="EdgeMark Screenshots" src=".github/assets/screenshot-light.png" />
  </picture>
</p>

# Install

```bash
brew install --cask ender-wang/tap/edgemark
```

Or download the latest `.dmg` from [Releases](https://github.com/Ender-Wang/EdgeMark/releases), install it, and then run this command in Terminal:

```bash
xattr -cr /Applications/EdgeMark.app
```

---

# Features

🪟 **Side Panel**

- 🔲 Borderless floating panel, full-height, always on top
- 🖥️ Works on every virtual Desktop and alongside fullscreen apps
- ✨ Smooth slide-in/out or fade animation (configurable) with edge activation — move mouse to screen edge to reveal
- 🖱️ Click outside or press Escape to dismiss the panel. Auto-hide keeps it open while the editor has focus.
- 📌 Pin to keep the panel open — survives focus changes, mouse exit, and Space switches (great for copy-pasting back and forth)
- 🔘 Edge-toggle mode — touch the edge to open and keep the panel open while you copy text back and forth, touch again to close (no ⌘P needed); Auto-hide stays the default
- 📐 Multi-display activation — choose the left or right edge. Exposed parts of offset displays work too. Moving between displays won’t open the panel.
- ⚙️ Click-only menus — turn off **Open menus on hover** in Settings → Behavior → Menus to open More Actions, Sort and Settings only by clicking. Hover is on by default.
- ↔️ Adjustable width — drag the inner edge to resize, saved across restarts
- 🧭 View modes — choose Default, Column, or Card in Settings; wide Column mode has a persistent draggable browser/editor split, while Card lays bounded note previews and folder cards with square note summaries out in a responsive Liquid Glass masonry grid
- 🪟 Panel style — toggle between Translucent and Opaque panel backgrounds
- 🎨 Panel tint — pick from a curated palette (System, Graphite, Slate, Sand, Sage, Rose)
- 🫧 Liquid Glass on macOS 26+ — enabled by default, follows the system appearance, and can be switched off for the Classic design; macOS 15.7 uses Classic automatically

✍️ **Markdown Editing**

- 👁️ Native TextKit 2 WYSIWYG editor powered by [swift-markdown-engine](https://github.com/nodes-app/swift-markdown-engine)
- 📑 Document Outline — open the outline from the editor header to keep headings (H1–H6) beside your note as you edit. The current section turns bold as you scroll. Click a heading to jump to it.
- 📝 Full Markdown: headings, bold, italic, code, lists, task lists, blockquotes, links, tables, wiki-links
- 🖼️ Inline images — paste (`⌘V`) or drag to embed; stored as co-located asset files alongside the note
- ✅ Checked task items are automatically struck through; uncheck to restore
- ▫️ Custom task-list checkbox symbols — pick the shape for `- [ ]`/`- [x]` items (Square, Circle, Diamond, Shield, Triangle, Star, Hexagon, Heart); display-only, notes stay standard Markdown
- 📋 Code blocks — change the syntax highlighting language or copy just the code in one click.
- 🔴 Native spell check, grammar check, and autocorrect (macOS system dictionary)
- ⚡ Slash commands (`/h1`, `/todo`, `/code`, `/quote`, `/table`, `/divider`, and more)
- ⌨️ Formatting shortcuts: `⌘B` bold, `⌘I` italic, `⌘E` inline code, `⌘K` link, `⇧⌘X` strikethrough
- 🔗 Click a rendered link to open it in the browser
- 🔍 Find & Replace (`⌘F`)
- 🔤 Customizable editor font and size — pick any installed font via the system font panel with live preview
- 🧮 LaTeX rendering — block (`$$...$$`) and inline (`$...$`) via SwiftMath

🗂️ **Notes & Storage**

- 📄 Plain `.md` files with no injected headers — open in any editor, sync with any service; metadata lives in a hidden `.edgemark/meta.json` sidecar
- 📝 Filename-backed titles — a note title is its exact filename stem, while the complete Markdown document (including its first heading) stays visible and editable; external-folder discovery never renames or rewrites notes
- 🏷️ Contextual headers — note and folder names stay visible at the top; hover briefly for the full path and note dates, or click a note title to rename it
- 📁 Finder-style drag-and-drop organization — drag notes into folders, folders into folders, or notes onto notes to group them; invalid drops are rejected, name conflicts use the existing alerts, and a small preview follows the cursor
- 🎨 Custom folder colors — tint any folder's icon with a palette color via right-click → Folder Color
- 📂 Multiple storage locations — switch between separate note folders (e.g. work and personal) from the menu bar (a quick switch that reverts on restart) or Settings; optionally pick one each time the app opens
- 💾 1-second debounced auto-save
- 🔍 Search shows all notes sorted by most recently modified when the query is empty — a quick "recent notes" feed
- 🏷️ Finder-style color tags (Red, Orange, Yellow, Green, Blue, Purple, Gray) with rename-able labels; multi-tag per note
- 🎯 Tag filter inside search — click tag dots to narrow results, multi-select acts as OR, combines with text search
- ☑️ Native macOS multi-selection — click / ⇧-click / ⌘-click rows, marquee-drag to box-select, then batch **Move**, **Tag**, or **Trash** from the right-click menu; conflicts in a batch are queued and resolvable
- 🔄 External file sync — edits from other apps are detected on panel open; prompts when both sides changed
- 🗑️ Trash with 30-day auto-purge and read-only preview
- 👁️ Hover-to-peek — hover over a note or folder row to preview its contents in a floating panel alongside the list; note previews render full Markdown with images, folder previews show subfolders and all notes inside

⌨️ **Keyboard & Shortcuts**

- 🌐 Global shortcut: `Ctrl+Shift+Space` toggles from any app (customizable)
- 🎹 Customize all eight panel shortcuts in Settings → Keyboard. EdgeMark checks for conflicts.
- ⏱️ Configurable activation delay and corner exclusion zones
- 🔑 Default panel shortcuts: `⌘N` new note, `⇧⌘N` new folder, `⌘F` search, `⌘P` pin/unpin
- 📋 `⇧⌘C` Copy Paths — copies absolute paths for selected notes, folders, or mixed selections, one path per line; does nothing when no row is selected
- 📑 `⇧⌘T` Show or hide the document outline.
- 👁️ `Space` to Quick Look — select a note or folder and press `Space` to preview; `↑↓` to browse, `Space`/`ESC` to dismiss
- 👆 Two-finger trackpad swipe right on the header to navigate back (configurable toggle and sensitivity)
- 👆 Two-finger swipe left/right on the editor or `⌘←`/`⌘→` to navigate between notes in the current folder

🔄 **Auto-Update & CI/CD**

- 🔔 In-app update check (GitHub Releases, 24h throttle)
- 📦 Download with progress bar, SHA256 verification, install & restart
- ⚙️ GitHub Actions build pipeline (unsigned Release, DMG, SHA256)
- 🍺 Homebrew Cask installation

🌟 **Quality of Life**

- 🌗 Appearance override: System, Light, or Dark mode
- 📌 Menu bar resident (no Dock icon)
- 🚀 Launch at login
- 📋 Copy as Plain Text, Markdown, or Rich Text — selection-aware in editor with right-click context menu
- 🎨 SF Symbol icons throughout all context menus
- 🔀 Smooth directional page transitions
- 🌍 English + Simplified Chinese + Hindi + Spanish + German (JSON-based, easy to contribute)

---

# Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for architecture overview, source tree, key patterns, localization guide, and development setup.

---

# License

EdgeMark is licensed under the [GNU General Public License v3.0](LICENSE).

# Acknowledgments

EdgeMark is built on top of these open-source projects:

| Project | License | Description |
|---------|---------|-------------|
| [swift-markdown-engine](https://github.com/nodes-app/swift-markdown-engine) | Apache 2.0 | Native Markdown editing with TextKit 2 and NSTextView, syntax highlighting with [highlight.js](https://github.com/highlightjs/highlight.js) via JavaScriptCore, and LaTeX rendering with [SwiftMath](https://github.com/mgriebling/SwiftMath). |
| [SwiftFormat](https://github.com/nicklockwood/SwiftFormat) | MIT | Code formatting tool used in the build pipeline |

---

# Star History

<a href="https://star-history.com/#Ender-Wang/EdgeMark&Date">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=Ender-Wang/EdgeMark&type=Date&theme=dark" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=Ender-Wang/EdgeMark&type=Date" />
   <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=Ender-Wang/EdgeMark&type=Date" />
 </picture>
</a>
