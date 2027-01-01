# The SwiftUI host

`-d:neonSwiftUI` builds an app on SwiftUI in place of UIKit on iOS and AppKit on macOS. It is the only way to draw on an Apple Watch, whose SDK has no `UIView`, `UIHostingController` or `UIViewRepresentable`. The code is `src/platform/swiftui/`, behind the same `src/platform/native/bridge.h` as the other hosts, so a program links one of them: they define the same C names.

```
msc build app.ms -d:neonSwiftUI                  macOS, in the Ion window of src/platform/macos/ion.ms
Target.defines: ["neonSwiftUI"], deploymentTarget: "18.0"     an Xcode project of Ion's
bash tools/watchSim.sh examples/watch/app.ms     an Apple Watch simulator, over ssh
bash bench/hosts/run.sh build && bash bench/hosts/run.sh run     UIKit against SwiftUI on an iPhone simulator of this Mac; PHONE=<udid> takes an iPhone
HOST=swiftui tests/ios/class.sh SettingsUITests  one class of the UIKit host's UI tests on this one
IOS_DEVICE=<udid> HOST=swiftui tests/ios/iphone.sh [class:example ...]     the same on an iPhone
```

`library.ms` compiles the Swift files while msc runs, through `build.sh`: 3.6 s once, then 0.03 s from `~/.metascript/cache/neon-swiftui`. SwiftUI here needs iOS 18, macOS 15 and watchOS 11.

## What SwiftUI is asked to do

Yoga has placed every node and a signal knows what it changed, so SwiftUI is given neither job. The person's bar, 2026-12-31: level with UIKit and AppKit or faster.

- **It holds the leaves near the screen, side by side.** At each frame of a scroll AttributeGraph marks and walks every view under the scroller though no body runs: 81% of the busy main thread in a sample. The cost follows the views held, not what changes.
- **It observes three counters a model** (`drawn`, `listed`, `placed`), not its fields. Neon raises them; `neonSettle` works a plane's list out once a turn.
- **It lays nothing out.** `Placed` is a `Layout` that answers with Yoga's rectangles.
- **A scroller's rows are made while it rests** (`RowsView.fill`): first those a quarter of a screen past each edge, then, one at a time, up to three screens further, as React Native's `VirtualizedList` renders its window. A row costs about 4.5 million instructions to make, and a scroll past rows already made costs what UIKit's does. With none made ahead a scroll took 0.67, one label 2.10 and 100 labels 23.0; with every row held 0.33, 2.12 and 86, 43 MB and 205 ms to the first screen. A scroll that goes on past the three screens makes its rows on the way. A watch makes none ahead. A row made ahead owes what changes in it and is drawn again when it comes near (`Model.raise`): drawn at once, 100 labels took 52.8 and 7.19 ms.
- **Each row of a scroller is a SwiftUI of its own** on iOS and macOS (`RowsView`), and a row that leaves gives its view to the next one. A label then has SwiftUI work in one row, and a scroll only in the rows that arrive.
- Text stays SwiftUI's own, and on a watch the scroller and buttons too, so its crown, momentum, haptics and bounce are the system's.

Each step alone, 100 rows (702 nodes) scrolled for 15 s on the watch simulator (M1 Pro, load 30 to 50), share of one core:

| given to SwiftUI | nodes | |
|---|---|---|
| all, nested | 702 | 64.2% |
| all but the invisible, side by side | 601 | 27.7% |
| near the screen only, rows nested | 49 | 11.2% |
| both | 38 | 10.9% |

SwiftUI by itself, no Neon, same simulator: 200 idle views cost nothing over an empty screen; a changed colour or offset about 12 us a view after the first, which costs 1.0 to 1.4 ms for the frame it wakes.

## Against UIKit

**On an iPhone 13 Pro** (iOS 27.2.1, msc 6d2d7fca562, 2027-01-01, `PHONE=<udid> bash bench/hosts/run.sh build`, then `run` twice; a pair of runs agrees within 2%). Main thread, ms a frame and million instructions a frame, 60 frames a second throughout:

| | UIKit | SwiftUI |
|---|---|---|
| scroll | 0.65 / 0.33 | 0.65 / 0.33 |
| one label a frame | 2.11 / 1.78 | 2.93 / 2.11 |
| 100 labels a frame | 6.87 / 69.0 | 6.79 / 23.6 |
| content on screen after launch | 154 to 163 ms | 135 to 151 ms |
| memory while it scrolls, and after 100 labels | 30, 44 MB | 32, 33 MB |

The first run after an install reads far too high (UIKit's scroll 0.81, its launch 261 ms): leave it out. The phone sets its clock by the load, so fewer instructions take the same time at 100 labels.

**On a simulator:** iPhone 17 Pro on an M3 Max, tree 67eee3cbe5, one pair back to back at load 16 (`bench/hosts/run.sh`). Main thread, ms a frame and million instructions a frame:

| | UIKit | SwiftUI |
|---|---|---|
| idle | 0.12 / 0.11 | 0.08 / 0.06 |
| scroll | 0.45 / 0.39 | 0.63 / 0.69 |
| one label a frame | 1.16 / 1.90 | 1.81 / 2.54 |
| 100 labels a frame | 11.4 / 73.5, 48 frames a second | 6.7 / 31.3, 60 frames a second |
| content on screen after launch | 639 ms | 707 ms |
| memory at the end | 57 MB | 37 MB |

A FlatList of 10,000 rows (`HOSTS_ONLY=list`), before the merge with the other lanes: 1.29 / 4.05 on UIKit, 0.88 / 1.41 on SwiftUI.

The load moves the time by a factor and the instructions hardly: compare a pair, never two days.

- **One label has a floor.** Sampled side by side, Yoga, Neon and Core Animation cost the two hosts the same; what is over is one SwiftUI update of the row, a third of the busy time. On an iPhone (Time Profiler, 10 s each, main thread 2.03 s on SwiftUI and 1.52 on UIKit) the program's own turn costs 0.73 and 0.83 s; SwiftUI's graph takes 0.55, of it 0.21 resolving the `Text` and 0.10 in `Placed`. A label drawn by UIKit would close it, and would no longer be SwiftUI. The words a screen reader is given are worked out only when something asks (`Named` in `speech.swift`): 2.35 to 2.10 on the phone, and 28.1 to 23.1 for 100 labels.
- **A scroll through SwiftUI's `ScrollView` has one too:** 0.98 ms with nothing watched and a list that never changes. Hence the system's own scroll view.
- UIKit builds all 707 views at mount; SwiftUI makes rows as they come near.
- Not measured: the render server's own time.

## Against AppKit

On a MacBook Pro M1 Pro (macOS 26.5.1, 2027-01-01, `bash bench/hosts/run.sh build appkit swiftui-mac`, then `run`), three pairs in both orders at load 19 to 30. Main thread, ms a frame and million instructions a frame, on a 120 Hz screen:

| | AppKit | SwiftUI |
|---|---|---|
| scroll | 3.34 to 3.51 / 16.1 | 1.10 to 1.16 / 1.37 |
| one label a frame | 1.50 to 1.57 / 1.92 | 1.40 to 1.53 / 1.46 |
| 100 labels a frame | 7.5 to 7.6 / 78, 98 frames a second | 5.9 to 6.0 / 56, 116 frames a second |
| main thread until content is on screen | 172 to 182 ms | 162 to 175 ms |
| memory while it scrolls, and after 100 labels | 29, 31 MB | 37, 38 MB |

The time from launch to content moved from 225 to 874 ms with the load and says nothing of either host.

## Tried and dropped

- **`ZStack` with offsets:** it asks each of its views for size and alignment whenever one changes.
- **A place carried by the view** (`layoutValue`): it is a trait, and one changed trait sends `ForEach` over the whole list. One label cost 4.2 ms, 1.3 without.
- **Observing the fields:** a label that widened its button had the list of all 702 nodes worked out again, 6 to 8 ms.
- **Drawing rows in a `Canvas`:** as cheap to scroll as leaves, but it has no touch or accessibility, and SwiftUI's `Text` in it took 12 ms a repaint where a kept `CTFrame` took 2.6. `Image(size:renderer:)` drew nothing; not traced.
- **SwiftUI's own stacks** (`VStack` of the same rows): 24 to 33% of a core to scroll. `LazyVStack` was not tried.

## What SwiftUI does without a message

- A watch's `ScrollView` draws and takes touches past its frame, up to the edge of the screen, so the host clips it.
- Insets read as zero inside `ignoresSafeArea`, and wrong (8.5 points for 53) around a view that cannot shrink.

## What is not SwiftUI's

SwiftUI places and draws; where it could not match the older hosts, their own code is used, so that a behaviour is written once.

- **A press and a drag** come from a hit test over the models (`touch.swift`), fed by a recognizer on iOS and an event monitor on macOS. SwiftUI tells neither where nor when to a view that must not take the event. A watch keeps SwiftUI's `Button`.
- **A drag and a scroll on a Mac** are told once a frame, before the program's own frame, and any other event first tells what waits (`moves.swift`; the rule is `docs/SCHEDULING.md`, "The frame").
- **A scroll** on iOS and macOS is `UIScrollView` or `NSScrollView` (`ScrollBox` in `scroller.swift`). A watch has neither and keeps SwiftUI's `ScrollView`.
- **A TextInput** is UIKit's or AppKit's (`src/platform/ios/input.m`, `src/platform/macos/input.m`), in both hosts. SwiftUI's `TextField` failed 12 checks of `ionInput`, and its binding tells nothing of a composition. Per input on an iPhone simulator at load 130 to 280: 1.6 to 2.3 ms and 59 KB, UIKit's host 3.4 to 4.2 ms and 120 KB, a `TextField` 0.7 to 1.4 ms and 43 to 47 KB. A watch keeps `TextField`.
- **A node that Pulse moves, a Modal, a node that starts to turn** is hosted in a `Mover` (`motion.swift`), whose layer takes the older hosts' keyframe tracks. With the main thread asleep for 500 ms SwiftUI's own animation stopped on macOS 26, and on iOS 26.5 whenever another view had changed just before; Core Animation went on. The first move of a node costs 0.5 ms on iOS, 0.7 on macOS.
- **WebView, Video, CameraView and `<Void>`** are the older hosts' views (`foreign.swift`), kept alive while they are scrolled away. **App services** on iOS are UIKit's files; on macOS Ion's.
- **An Svg** is drawn by `src/platform/apple/svg.m` in every host, here in a `Canvas`. 24 of them changing at each frame on an M1 Pro: 7.0 ms a frame against 11.9 in a hosted view. On an iPhone simulator, at a load that went over 20, `Canvas` showed fewer frames (30 to 52 a second against 40 to 59).
- **A Mac's accessibility tree** is answered by the root (`speech.swift`): SwiftUI has no word for most of AppKit's roles.

## What an app author sees, against the older hosts

- On macOS, Tab moves between inputs with the blur told first, and `maxLength` holds for a composition once it is over. The AppKit host does neither (`NEON_SWIFTUI` in `src/platform/macos/input.m`).
- An endless animation goes on after the app returns from the background; on the UIKit host it stops.
- A Text in a taller box stands at its top, as on AppKit; UIKit centres it. `writingDirection` works on a plain text; the UIKit host drops it.
- A Mac reports dark mode, and draws a Switch's `trackColorOff`.
- A `<Void>` clears to its own `backgroundColor`, to black on the older hosts.
- On iOS a row more than three screens away enters the accessibility tree once something reads the screen: every row is then made and held, as React Native's ScrollView stops culling.
- XCTest finds what `accessibilityElementsHidden` hides, and the text inside an accessible view, as elements of their own. SwiftUI does so by itself (iOS 26.5, an app of plain SwiftUI with `accessibilityHidden(true)` and with `accessibilityElement(children: .ignore)`). A walk of the tree inside the app finds neither. It also calls a button behind a Modal hittable, though a tap there does not reach it. The UI tests leave those asserts out on this host (`findsWhatSwiftUIHides`).
- On a watch: no focus or blur event, no clipboard, one tap for every haptic, no camera, no share sheet (`Share.share` stops the program with an error). `Platform.OS` reads `ios`. It opens `tel:` and `sms:` alone.

## Traps

- **Each node is one SwiftUI view, whatever it holds.** `Placed` pairs views with nodes by their order.
- A child view with the same `model` is not drawn again unless it reads `model.drawn`.
- `.opacity` fades each child alone; `.compositingGroup()` before it fades the group.
- `UIHostingConfiguration` makes one element of all it holds for a screen reader, unless its content is told to `.contain`.
- Move a hosted view by `UIView.transform3D` and not by its layer: only then does SwiftUI tell a screen reader the new place.
- AppKit takes the text out of its field editor after it has told the blur. A field that leaves the window before that is empty when it comes back.
- An input loses the focus when a view above it changes its kind of place (`Model.whole`), so `tellInput` decides that when the input is added.
- `accessibilityAction` makes a view a button. SwiftUI takes a paragraph's direction from its first letter only. Both roots force left to right, because Yoga has mirrored already.
- AppKit resets a layer's transform when its view enters a window and at each resize. SwiftUI's own macOS views count y from the bottom, so a moved layer needs a flipped parent: read off the layer the values look right while the picture goes the other way.
- `UIHostingConfiguration` applies the safe area. UIKit does not hit a control moved outside its frame unless `point(inside:)` says so. A hosted `UIView` gets no `setBounds:`.
- iOS keeps the scene settings of an app that was installed before. An app that ran on SwiftUI's own `App` and is then updated to this host stays black until it is deleted, and says nothing; an update from the UIKit host is fine.
- Swift's `UIApplicationMain` traps on a nil argv.
- `NSTextView` posts no `textDidChange` while text is marked; AppKit moves the focus on Tab inside `[super textDidEndEditing:]`.
- No touch under the status bar reaches this host, on the iOS 26.5 simulator and on an iPhone with iOS 27.2; UIKit's host gets it on the iPhone. A header that leaves out the top inset has a dead back button here.
- A view that reads the model's fields and not `model.drawn` keeps what it said before: a checkbox went on as "unchecked".
- What the modal trait covers is the SwiftUI it is said in, so a Modal says it outside its own `Mover`.

## Not written, not checked

- Not written: an area has no keys, input method or cursor shapes; a watch's area takes one finger and no crown; a refresh a program starts itself shows no spinner on a watch.
- Not checked: VoiceOver itself, a real input method, a live camera, a second monitor, a push or pop seen mid-way on an iPhone.
- Borders and shadows: no native host draws them, UIKit and AppKit included.

msc has no watchOS target, so a watch app builds as iOS code against the watch's SDK and `when (ios)` holds there.
