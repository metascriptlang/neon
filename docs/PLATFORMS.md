# Platforms

What an app author gets on each host. The code says which bridge functions exist; this page says what that means for
a component, and owns the gaps a host accepts without drawing.

Two rules, the person's (2026-10-18/19):

- **Core is primitives and core components.** A component composable from them (Picker, Slider, DateTimePicker, Carousel)
  lives in neon-ui, is written once, and runs wherever the primitives below run.
- **A prop a host cannot honour is accepted and ignored**, so code written for one host does not abort on another. Every
  such gap is listed under the table. An unknown prop name still aborts by name.

| component | iOS | Android | Web | Windows | macOS |
|---|---|---|---|---|---|
| View, Text, Pressable | yes | yes | yes | yes | yes |
| ScrollView | yes | yes | yes | yes | yes |
| TextInput (single, multiline, secure) | yes | yes | yes | yes | yes |
| Image | yes | yes | yes | aborts | yes |
| Switch | yes | yes | yes | aborts | yes, colours ignored |
| ActivityIndicator | yes | yes | yes | aborts | yes |
| Modal | yes | yes | yes | aborts | yes, Escape closes |
| InputAccessoryView | yes, above the keyboard | renders nothing | renders nothing | renders nothing | renders nothing |
| WebView | yes | yes | yes, an iframe | aborts | yes |
| Video | yes | yes | yes | aborts | yes |
| CameraView | yes | yes | yes | aborts | yes; `facing` and `flash` not yet measured |
| Svg | yes | yes | yes | aborts | yes |
| `niMeasureInWindow` geometry export | not yet | not yet | not yet | not yet | yes |

"aborts" means the host stops with `<function> is not implemented on <host> yet`. That is a missing port, not a refusal:
`src/platform/windows/bridge.cpp` and `src/platform/macos/bridge.m` mark each one with `UNIMPLEMENTED`. A component
other than the primitives aborts on Windows with `native host: <tag> has no renderer on this host`, because no Windows
renderer registers with `src/platform/native/elements.ms`. The geometry export is macOS-only until pi-93968's common-host slice lands it
in `src/platform/native/bridge.h` and the other hosts.

Where each cell is proved:
- **iOS and Android:** the device lanes, `tests/ios/counterUITests.swift` and `tests/android/lane.sh`.
- **Web:** `tests/browser/`.
- **macOS:** the `examples/macosNative/*.ms --check` table in `docs/MACOS.md`.
- **Windows:** the same kind of table in `docs/WINDOWS.md`.

Two hosts render a narrower set:
- **The full-window `<Void>` host** (`src/platform/void/host.ms`) draws View, Text, TextInput and ScrollView, and renders
  any other tag as an empty group, without an error.
  A Portal with no mount node and a Modal open over the whole area, and inside its pane for a guest; Escape asks the
  topmost Modal to close, and its `fade` and `slide` are accepted and not drawn.
  Its TextInput edits by itself, on the model of `src/render/textEditing.ms`, which the terminal shares: the editing is
  Flutter's (`packages/flutter/lib/src/widgets/{editable_text,default_text_editing_shortcuts,text_selection,undo_history}.dart`
  at f101991), the props are React Native's. Two things leave Flutter: Ctrl+Y also redoes on Windows and Linux, as their own
  fields do, and an undo right after typing can be redone, where Flutter drops the last half second. In a page the model
  edits too, not the page's own input, because the caret must follow the rows Void drew (Zed's web backend does the same).
  It has no right-click menu, spell check, autocorrect, macOS accent popup, Linux middle-click paste or blinking caret, and
  the props of an on-screen keyboard do nothing. Proof: `tests/device/textField.ms`, a real keyboard and mouse in an Ion
  window.
- **The terminal host** (`src/platform/terminal/host.ms`) maps View, Text, TextInput and Pressable to boxes. It drops layout styles except `display: "none"`, which hides the view and its descendants as in React Native.
  `runTerminal(app)` (`src/platform/terminal/run.ms`) runs an app on a real terminal: the alternate screen, one synchronized write per 16 ms frame and nothing while idle, resize, and the terminal restored on every exit. It also reads the keyboard: Tab and Shift-Tab move focus, Enter and Space press a focused Pressable, a click presses the Pressable under the cell, a focused TextInput edits (typing, paste, and readline's keys as Codex's prompt takes them, `codex-rs/tui/src/bottom_pane/textarea.rs` at 8b1e39721; it selects nothing and undoes nothing), and Ctrl-C ends the app like SIGINT. `input: false` runs a display-only app. Proof: `bash tests/terminal/run.sh` (python3 pty harness, tmux check when installed).

## Desktop back input

A desktop has no hardware back key, so a host maps the inputs a browser maps to history back onto `dispatchHardwareBackPress()`, the call Android's back makes: `BackHandler` listeners run in reverse order and a navigator pops when no listener consumes it. No UI framework in `~/projects` defines this; the convention is the browser's (Chrome and Safari map the mouse back button, Cmd+[ on macOS and Alt+Left elsewhere to history back) and Apple's HIG and the Windows guidelines leave those chords to the app. Escape is not back, and forward (button 5, Cmd+], Alt+Right) is not mapped because `BackHandler` has no forward.

| host | mouse back button (button 4, on release) | Cmd+[ (macOS) / Alt+Left (Windows, Linux) |
|---|---|---|
| full-window `<Void>` over Ion (`src/platform/ion/window.ms`) | yes | yes, unless a focused node's `onKeyDown` stops propagation |
| full-window `<Void>` over sokol (`src/platform/sokol/input.ms`) | no: sokol delivers only buttons 1 to 3 | yes, unless a focused node's `onKeyDown` stops propagation |
| macOS native views (`src/platform/macos/ion.ms`) | yes, not run on a device | no: Ion's key events reach only its own content view, not a native view holding focus |
| Windows native views (`src/platform/windows/ion.ms`) | yes, not run on a device | Alt+Left, not run on a device; it is taken before the focused native view |
| terminal, browser | no: the browser's own history back applies | no |

## Pointer lock and full screen

`requestPointerLock()` on the `ref` of a `<View>` or a `<Void>` hides the cursor and gives that element every pointer
event, with `movementX` and `movementY`, until `exitPointerLock()`: a number field dragged past the edge of the screen, or
the camera of `<PointerLockControls>`. The contract is W3C's Pointer Lock 2.0. The lock also ends on Esc, when the window
loses its focus and when the element leaves the tree, and `onPointerLockChange` says so. Where the pointer cannot be
locked, the promise is rejected with the reason. On a `<View>`'s `ref` the three calls are extension functions
(`src/components/pointerLock.ms`), imported by name, so that a page that never locks the pointer carries none of it.

| host | lock | full screen |
|---|---|---|
| full-window `<Void>` over Ion, and a guest in it | yes; on Linux the window must be X11, for GTK4 has no lock on Wayland | `setWindowFullscreen(on)` in `src/platform/ion/window.ms`, borderless |
| full-window `<Void>` over sokol, a page's wasm canvas included | yes, without `unadjustedMovement`; in a page a refusal by the browser is not heard yet, so the promise stays open (`~/metascript/.inbox/void/2026-12-26-the-web-does-not-say-that-it-refused-a-mouse-lock.md`) | not exposed |
| browser (DOM) | yes, only during a press or a key | the page's own |
| macOS and Windows native views, phones, terminal | refused: the host has no pointer to lock | none |

Proof: `tests/platform/voidPointerLock.test.ms`, `tests/browser/pointerLock.mjs` in a real Chrome, `tests/device/pointerLock.ms`
in an Ion window on macOS.

## Device APIs on an Ion desktop host

macOS and Windows install each of these when the app imports it (`src/platform/ion/`); any other device API throws `<API> is not available on this host`.

| API | macOS and Windows | reference |
|---|---|---|
| Vibration | accepted, no effect | RN macOS `RCTVibration.mm:25` plays `kSystemSoundID_Vibrate`, which a Mac cannot do; react-native-web `Vibration/index.js` skips the call when `navigator.vibrate` is absent. RN macOS logs an error on `cancel` (`RCTVibration.mm:46`); Neon does not |
| Haptics | accepted, no feedback | the browser host does the same where `navigator.vibrate` is absent; expo-haptics is not on disk, so its unsupported-platform behaviour is not read |
| Notifications | an immediate one (`trigger: null`) posts through Ion's `notify`; a click is a response with the title, body and data posted under that id | a `trigger`, `content.badge`, cancel and dismiss throw naming the call; `subtitle` and `sound` are ignored; on macOS the process needs an app bundle (`~/metascript/.inbox/ion/2026-10-25-notify-aborts-a-process-outside-an-app-bundle.md`) |
| NetInfo | throws | Ion has no network API; react-native-netinfo is not on disk |

## Accepted and ignored

| host | prop | why |
|---|---|---|
| macOS | Switch `thumbColor`, `trackColorOn`, `trackColorOff` | `NSSwitch` draws in the system accent colour and has no tint API; RN macOS's `RCTUISwitch : NSSwitch` cannot either |
| macOS | ActivityIndicator `color` in an inactive window | the tint is a `CIColorPolynomial` filter and shows faintly while the window is inactive |
| Android, Web, macOS, Windows | TextInput `inputAccessoryViewID` | only iOS has a keyboard accessory; RN's `InputAccessoryView.js:95-113` renders null elsewhere (and warns on Android, which Neon does not) |
| macOS | dark mode, font scale | `niColorScheme` answers light and `fontScale` answers 1 (`docs/MACOS.md`, not measured) |

Per-host differences that change behaviour rather than drop a prop are in `WORKAROUND.md`. M2 and M3 cover the pickers,
R4 the browser WebView, R5 video playback, and X5 the camera.
