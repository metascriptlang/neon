# The SwiftUI host

`-d:neonSwiftUI` builds an app on SwiftUI in place of UIKit. It is the only way to draw on an Apple Watch, whose SDK has no `UIView`, `UIHostingController` or `UIViewRepresentable`; on iOS and macOS it stands beside UIKit and AppKit. The code is `src/platform/swiftui/`, behind the same `src/platform/native/bridge.h` as the other hosts, so a program links one of them: they define the same C names.

```
bash tools/watchSim.sh examples/watch/app.ms     an Apple Watch simulator, over ssh
bash bench/hosts/run.sh build && bash bench/hosts/run.sh run     UIKit against SwiftUI on an iPhone simulator of this Mac
```

## What SwiftUI is asked to do

Yoga has placed every node and a signal knows what it changed, so SwiftUI is given neither job. The person's bar, 2026-12-31: level with UIKit and AppKit or faster.

- **It holds the leaves near the screen, side by side.** At each frame of a scroll AttributeGraph marks and walks every view under the scroller though no body runs: 81% of the busy main thread in a sample. The cost follows the views held, not what changes.
- **It observes three counters a model** (`drawn`, `listed`, `placed`), not its fields. Neon raises them; `neonSettle` works a plane's list out once a turn.
- **It lays nothing out.** `Placed` is a `Layout` that answers with Yoga's rectangles.
- Text, buttons and the scroller stay SwiftUI's own, so the watch's crown, momentum, haptics and bounce are the system's.

Each step alone, 100 rows (702 nodes) scrolled for 15 s on the watch simulator (M1 Pro, load 30 to 50), share of one core:

| given to SwiftUI | nodes | |
|---|---|---|
| all, nested | 702 | 64.2% |
| all but the invisible, side by side | 601 | 27.7% |
| near the screen only, rows nested | 49 | 11.2% |
| both | 38 | 10.9% |

SwiftUI by itself, no Neon, same simulator: 200 idle views cost nothing over an empty screen; a changed colour or offset about 12 us a view after the first, which costs 1.0 to 1.4 ms for the frame it wakes.

## Against UIKit

iPhone 17 Pro simulator on an M3 Max, tree dd74e64a1, one pair at load 240. Two pairs before it, at load 35 to 70, gave SwiftUI 1.46 to 1.65 for a scroll and 1.30 to 1.31 for one label, and otherwise the same order. Main thread, ms a frame:

| | UIKit | SwiftUI |
|---|---|---|
| idle | 0.08 | 0.12 |
| scroll | 0.45 | 1.30 |
| one label a frame | 1.13 | 1.35 |
| 100 labels a frame | 14.9, 42 fps | 6.1, 60 fps |
| memory at the end | 62 MB | 33 MB |

- **A scroll has a floor.** SwiftUI's `ScrollView` with nothing watched and a list that never changes takes 0.98. A `UIScrollView` under SwiftUI with Neon's lists takes 0.79, on iOS only.
- UIKit builds all 707 views at mount; SwiftUI makes rows as they come near.
- Not measured: a device, AppKit, the render server's own time.

## Tried and dropped

- **`ZStack` with offsets:** it asks each of its views for size and alignment whenever one changes.
- **A place carried by the view** (`layoutValue`): it is a trait, and one changed trait sends `ForEach` over the whole list. One label cost 4.2 ms, 1.3 without.
- **Observing the fields:** a label that widened its button had the list of all 702 nodes worked out again, 6 to 8 ms.
- **Drawing rows in a `Canvas`:** as cheap to scroll as leaves, but it has no touch or accessibility, and SwiftUI's `Text` in it took 12 ms a repaint where a kept `CTFrame` took 2.6. `Image(size:renderer:)` drew nothing; not traced.
- **SwiftUI's own stacks** (`VStack` of the same rows): 24 to 33% of a core to scroll. `LazyVStack` was not tried.

## What SwiftUI does without a message

- A `ScrollView` draws and takes touches past its frame, up to the edge of the screen, so the host clips it.
- Insets read as zero inside `ignoresSafeArea`, and wrong (8.5 points for 53) around a view that cannot shrink.

## Text input

`TextInput` is SwiftUI's `TextField`, vertical when `multiline`, and `SecureField` for a password. `examples/watch/inputs.ms` was typed into through XCTest on both simulators, 2026-12-31: a text the program rewrites, a limit, a submit that moves the focus, line breaks, and on iOS a field scrolled off the screen that goes on taking keys.

- **A field writes its text again only when the value it reads differs from the last.** A text the limit refuses is therefore given back for one update and then taken away; without that the field goes on showing it.
- **A field being typed in stays in its plane when it scrolls away,** or the keyboard would close.
- **The keyboard** is reported from UIKit's notification on iOS, as on the UIKit host, and kept out of the safe area.

On a watch the system types on a screen of its own, and the program hears the text and the submit when it closes. Seen there: no focus or blur event, and `focus()` opens nothing. Its SDK has no `TextEditor`, caret or keyboard type, so `selection` is named as unwritten and `keyboardType` does nothing. A field draws itself there as a button wider than its text in every style, so the host draws the text and lays the field over it unseen.

`onKeyPress` and `inputAccessoryViewID` are not written. Not tried: an input method that composes, macOS.

## Pictures, text and controls

`examples/watch/images.ms`, `texts.ms` and `controls.ms`, looked at on both simulators, 2026-12-31.

- **Each node is one SwiftUI view, whatever it holds.** `Placed` pairs views with nodes by their order. A picture that had not loaded gave no view, and all after it stood one place too early.
- A picture is fetched by `URLSession` (`file:`, `data:`, `https:`) and decoded away from the main thread. `blurRadius` is SwiftUI's blur, in points; the UIKit host blurs in the picture's own pixels, so a large picture shown small is softer here.
- A stretch of text that takes a press is a link inside one `Text`. It reports down, up and press together, at the middle of the whole text.
- A pull to refresh is SwiftUI's own, so a program that sets `refreshing` by itself shows no spinner.

`examples/watch/services.ms` keeps a count in `AsyncStorage` between launches and shows `useNetInfo()`, on both simulators. The device, the time zone and, on iOS, the clipboard read right there too; the haptics and the vibration were called, and a simulator plays neither. `Geolocation` and `Notifications` build for both and were not run. A watch has one tap for every haptic impact and no clipboard: calling it stops the program and says so. A new service opens in two places, `src/platform/native/<name>.ms` and `src/api/<name>.ms`: left shut in the second, its call throws.

`examples/watch/alerts.ms` was answered by touch on both simulators: an alert is SwiftUI's own, shown one at a time, and `AppState` told inactive, background and active on iOS. A notification permission was asked and granted on iOS, and a link opened the app there both running and from cold. `Linking.getInitialURL()` is empty while the app mounts: SwiftUI hands the first link over later, so the `url` event brings it. On a watch the permission and the links were built and not run; it opens `tel:` and `sms:` alone, and has no camera to ask for. `Platform.OS` reads `ios` on a watch.

## Not written

- `thumbColor`, `hidesWhenStopped={false}`, `keyboardShouldPersistTaps`, the colour and title of a refresh, `writingDirection`, `hitSlop`, `accessibilityActions`, `accessibilityViewIsModal`, `accessible` on a plain view, the other app services (accessibility, share, action sheets, settings, capture, sound), void areas, and the components of `src/platform/native/elements.ms` other than `<Switch>` and `<ActivityIndicator>`. The host names a prop or call it lacks once on stderr.
- `<FontFaces>` on a watch: it reads its files through `void2d/fontLoad`, which brings Void's Metal backend into the build, and the watch's SDK has no Metal header. An installed family works.
- Borders and shadows: no native host draws them, UIKit and AppKit included.

msc has no watchOS target, so a watch app builds as iOS code against the watch's SDK and `when (ios)` holds there.
