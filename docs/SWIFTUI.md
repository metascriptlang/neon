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

iPhone 17 Pro simulator on an M3 Max, tree dd74e64a1, one pair at load 240; four earlier pairs at load 35 to 110 agree. Main thread, ms a frame:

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
- For seconds after launch a background thread looks up the types of the views (`TypeDescriptorCache`) and fills a core on the simulator: leave it out of a measurement.

## Not written

TextInput and focus, borders and shadows, image sources other than `data:`, registered fonts, scroll options, light and dark changes, app services, void areas, and the components of `src/platform/native/elements.ms` (`<Switch>` and the rest). The host names a prop or call it lacks once on stderr. msc has no watchOS target, so a watch app builds as iOS code against the watch's SDK and `when (ios)` holds there.
