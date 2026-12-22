<img src="docs/icon.png" width="96" alt="Aside icon">

# Aside

Notes and to-dos, kept to one side. For macOS 15 and later (Apple Silicon). In English and Italian.

- Light, resizable windows that can stay on top of everything else
- Rich text, lists and checklists; completed tasks can be hidden, removed and restored
- Automatic local saving: no account, no external service
- Library, menu bar list, global shortcuts, light and dark themes
- Interactive widgets: tick tasks off right from the desktop, and choose which memos each widget shows

## Install

For macOS 15 or later, on a Mac with an Apple chip.

1. Download the DMG from the [latest release](https://github.com/vinzbarbuto/Aside/releases/latest), open it and drag Aside to Applications.
2. Open Aside. macOS blocks it, because the app is not notarized by Apple: close the message.
3. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway** next to Aside, then confirm.

Steps 2 and 3 are needed once for each version you download. To update, quit Aside and replace it with the new version:
your memos are not touched.

## Build

    scripts/build.sh      # creates dist/Aside.app, widget included
    scripts/dmg.sh        # creates dist/Aside-<version>.dmg, to share
    scripts/test.sh       # tests: model, storage, editor, windows, widget, translations

Built and tested with Xcode 27.3 on macOS 27.3. Xcode is required, selected with `xcode-select`: it generates the App
Intents metadata for the widget's buttons. You can also open the folder in Xcode as a Swift package to edit the code and run
the tests; use `scripts/build.sh` to assemble the app with its widget.

To sign with a certificate: `SIGN_IDENTITY="Developer ID Application: …" scripts/build.sh`. To try the app
without touching your own memos: `open --env ASIDE_HOME=/path/to/test dist/Aside.app`.

## Architecture

| Module | Contents |
|---|---|
| `AsideCore` | Block-based memos, pure list operations, Markdown, storage. No UI |
| `AsideKit` | Store, editor (AppKit), windows (AppKit), views (SwiftUI), menus and shortcuts |
| `Aside` | Entry point |
| `AsideWidget` | WidgetKit extension: reads memos and records ticks |

- **Windows and text in AppKit, controls in SwiftUI.** Window level, Spaces and dragging need `NSWindow`; interactive
  checkboxes, animated strikethrough and collapsible lines need `NSTextView` with TextKit 1.
- **Meaning is separate from appearance.** The editor stores block kind and style; `EditorTheme` derives fonts and colors.
  To add a style, start from `InlineStyle`.
- **Hiding does not change the text.** Completed tasks are collapsed to zero height by the layout. "Remove" moves them to
  the memo's archive, from which they can be restored.
- **The widget does not modify memos.** Ticks go to the `Widget` folder next to `Memos`; the app, the only one that writes
  memos, applies them at once or at the next launch. Two processes never overwrite each other.

## Languages

Choose English, Italian or the system language in Settings; the app and the widget change at once. The widget gallery
is drawn by macOS and always follows the system language.

The keys are the English text in the code, wrapped in `tr("…")`; translations are in `Resources/App` and
`Resources/Widget`. To add a language, copy `it.lproj`, translate the values and add the language to
`Language` and to `CFBundleLocalizations` in both `Info.plist` files. A test fails if an Italian translation is missing or unused.

## Data

Up to version 1.0 the app was called Foglio. At its first launch Aside copies Foglio's memos and preferences; the old folder
is left untouched. Widgets must be added again.

`~/Library/Application Support/Aside/Memos`, one JSON file per memo, written atomically within about half a second.
Unreadable files go to `Damaged` and are never deleted. The trash keeps memos for 30 days.

## macOS limits

- **A widget cannot contain a text editor** or stay above other windows: writing happens in memo windows.
- **Widget options need an Apple developer team.** With a local signature macOS never passes them to the extension, and the
  widget would not load. So the memo to show is chosen in Settings, per widget size, or with the arrow in the widget.
- **Without an Apple certificate** the signature is local: on other Macs the first launch must be
  allowed by hand (see Install). Avoiding it requires notarization.
- **The Command Line Tools alone** can run the tests but not build the app. SwiftUI 27 uses macros that ship only with Xcode,
  so in that case `scripts/env.sh` picks the 26 SDK.

## Shortcuts

| | |
|---|---|
| ⌃⌥N, ⌃⌥M | New memo, memo list (from any app) |
| ⌘N, ⌘0, ⌃⇥ | New memo, library, next memo |
| ⇧⌘L, ⇧⌘U | Checklist, mark as completed |
| ⇧⌘J, ⇧⌘K | Hide or remove completed tasks |
| ⌥⌘1, ⌥⌘2, ⌥⌘0 | Title, heading, text |
| ⌥⌘3, ⌥⌘4 | Bulleted list, numbered list |
| ⌘B ⌘I ⌘U, ⇧⌘E, ⌘+ ⌘- | Styles, highlight, size |
| ⇥ ⇧⇥, ⌃⌘↑ ⌃⌘↓ | Indent, move line |
| ⌥⌘P, ⌥⌘M, ⌘1…⌘8 | Keep on top, collapse to bar, color |

At the start of a line: `[] ` task, `- ` list, `1. ` numbers, `# ` title, `## ` heading.

## License

[MIT](LICENSE)
