# Neon — bug rows still being carried

Open framework bugs of Neon itself. A compiler bug is NOT written here: it is a card in
`~/metascript/.inbox/compiler/` and, once registered, an `L<n>` entry in
`~/metascript/recompiler/docs/KNOWN-ISSUES.md`. The 148 compiler rows this file used to carry were
handed over on 2026-09-20 —
`~/metascript/.inbox/compiler/2026-09-20-neon-bugs-md-compiler-rows-handover.md`, full text at
`git show c00bd2b:BUGS.md`.

Toolchain facts are not written down here: `msc --version` and `cat ~/.metascript/BUILD` answer
them. What the suite passes is not written down here either: `bash tests/run.sh`, read by its exit
code, answers that.

**Rule for this file:** every number is a measurement with the command that produced it. A row that
cannot be reproduced is re-measured and rewritten, never corrected on top.

Baseline compatibility findings and later scoped regression pointers are indexed in
[the dated RN/Flutter primitive audit](docs/PRIMITIVE-COVERAGE.md).
Historical risk labels are not automatically open runtime rows or whole-host parity claims.

---
## §3 — Neon-side and environment

Open Neon-side rows first, then sites parked on a card in another repo's inbox; each parked row
names the card and the site, and nothing is worked around in `src/`. Rows closed before
2026-09-20 were dropped with §2 — they are in this file's history at `git show c00bd2b:BUGS.md`,
and the invariants that outlived them were moved to the head of the test that pins each one.

- **OPEN 2026-12-07 — the gate's known reds on main.** Each file red on main `640481da` in the
  full gate on rtx (2026-12-05) and again on main `10127c37` with msc `b0f951fdd31`, one file at a
  time on d87 (`run-remote.sh --cores 4 -- msc test <file>`), so a land can tell a new red from these:
  - `tests/api/apis` "Platform names the compile-time OS and selects its entry, then native, then default" (823/824)
    and `tests/platform/desktopBack` "a keydown handler that stops propagation keeps the chord from going back"
    (834/835), on rtx with msc `7fd2d75948d` once the holderType crash was fixed (2026-12-08). Not traced.
    On rtx `desktopBack` also lacks the X11 and libnotify headers.
  - `tests/render/flatList`: `Wrong number of type arguments to 'createSignal': expected 0, got 1`
    (`:989`), the PARKED row below.
  - `tests/components/flutterListsApp`: `Wrong number of type arguments to 'moved': expected 0, got 1`
    (`examples/components/flutterLists.ms:149`), alone and in the gate's native index, on rtx 2026-12-11. Same family as
    flatList; not traced.
  - `tests/render/scene3dSpotLight`, `scene3dSkin`, `scene3dLook`, `scene3dCamera`, `scene3dDecal`,
    `scene3dLine`: Neon's scene3d tests against Void's current void3d; errors and repro in
    `~/metascript/.inbox/neon/2026-12-07-scene3d-reds-on-main.md`.
  - `tests/platform/ionSystemFace` (`text presentation: 0` on d87; red on rtx too):
    `~/metascript/.inbox/neon/2026-11-12-ionsystemface-red-on-windows.md`.
  - `tests/platform/voidFont` "a fallback family the host cannot find … is refused by name"
    (`missing fallback: ` empty), on rtx and d87. Not traced.
  - `tests/render/scene2d`: the run stops with `Error: unreachable` after `TileGroup: first/count must be nonnegative`
    halts reactivity, on d87 and rtx with msc `864310add1fe`, identical on main `08791178`'s sources (2026-12-15). Not traced.
  - Device programs on this Mac, identical on main `17c29519` with msc `e3c1f01c8c6e` (2026-12-09; `raiserTable` passes
    since msc 3ca7333b47d4, 2026-12-11): `renderTexture` (does not build:
    `Scene2D.context` drift, like `tests/platform/voidRetain`), `voidLayerOrder` (prints neither PASS nor FAIL). Not traced.
  - `tests/macros/spreadMapRejected.ms --target=js`: refused as `<div> has no attribute 'size'`, not
    with the spread message, because std's `Map` declares its storage as public fields. Parked on
    `~/metascript/.inbox/compiler/2026-12-08-std-map-set-storage-is-public-fields.md` and, for the
    macro to skip a private field as TypeScript's spread does,
    `~/metascript/.inbox/compiler/2026-12-08-macro-type-object-has-no-field-visibility.md`.
  - Also red on main `0f4c4ea2` and identical on `wt/animation-android` `07b0e31c`, rtx, msc
    `e3c1f01c8c6e`, 2026-12-09 (`run-remote.sh --host rtx --ab -- msc test [--target=js] <file>`):
    `tests/apps/motionShowcase --target=js` ("the cards enter staggered …", `staggered: 0.0533… 0`,
    108 passed, 1 failed); `tests/platform/ionStorage --target=js` (`Cannot resolve module 'std/os'`);
    `tests/render/scene3dBorrow --target=js` (`requireBrowserBackend`: no `-d:webgpu`/`-d:webgl2`);
    `tests/platform/windowsLayerCurve --target=js` (`wlcBuild is not defined`);
    `tests/platform/voidRetain` (`Scene2D` has no `context`, `viewInit`) and
    `tests/render/scene2dLabelStyle` (`TextErrorKind` has no `RightToLeftNeedsBidi`), Neon against
    Void's current main; `tests/platform/raiser3d`; the refresh lane's
    `tests/refresh/state.ms#Row|RowProps did not mount: row setup failed` (6 lines). Not traced.
  - Seen once, not reproduced: the terminal pty lane's "resize leaves the app idle afterwards: 30
    bytes after the repaints" in the full gate on rtx (2026-12-09), then green 3 of 3 on main and 3
    of 3 on the branch alone on rtx. In the same gate about 40 scene3d/scene2d/raiser files stopped
    at `compile failed for …/void/src/void3d/pick.ms` and the refresh lane at `Cannot resolve module
    'pulse/src/…'`: the host's sibling checkouts at that moment; `tests/render/scene3d` and the
    refresh lane ran without either an hour later on both trees.

- **OPEN 2026-11-12 — iOS: the Counter's first Text draws under the status bar.** `examples/ios`
  (`examples/components/counter.ms`) on an iPhone 17 Pro simulator: the title "Neon Counter" is hidden behind
  the status bar, only fragments of its glyphs show between the clock and the indicators, while "0", the buttons
  and "even" sit below it. The same on neon `5ee483f0` and with the text-measure change, so it is not text sizing;
  not traced (safe area versus the root's frame is the first lead). Reproduce: build the project with
  `ion generate examples/ios/project.ms`, install on a fresh simulator, `xcrun simctl io <device> screenshot`.

- **OPEN 2026-11-09 — Chrome: `setTheme` recolours only nodes styled by one sheet entry.** An entry
  `card: { backgroundColor: theme.brand }` mounted three ways, then `setTheme({ brand: "#c00" })`: `style={s.card}`
  went from rgb(51, 51, 68) to rgb(204, 0, 0), while `style={[s.card, s.pad]}` and
  `style={{ backgroundColor: theme.brand }}` stayed at rgb(51, 51, 68) (a scratch `tests/browser` file run by
  `tests/browser/run.sh` on m1m, msc of that day). Only a class rule spells `var(--brand)`; a merged or
  inline style holds the token's value. StyleX's `defineVars` writes the variable in inline values too. Nothing
  calls `setTheme` outside `tests/style` (neon, alloium and dashboard, 2026-12-22), and off the browser it does nothing by design
  (`docs/STYLE.md` §9).

- **OPEN 2026-11-08 — a native `-d:server` build on macOS imports Ion.** The desktop branch of `src/api`
  (`linking.ms`, `clipboard.ms`, `appState.ms` and their siblings) excludes `js` and `raiser` but not `server`, so
  `tests/ssrParity/run.sh` cannot build its C server on m1m: `'SDL3/SDL.h' file not found` from
  `ion/src/platform/macos/state.h`. A JS server build had the same fault until `63fb847e`.

- **OPEN 2026-11-08 — Chrome: a camera pick after a canceled library pick never opens its file
  input.** `tests/browser/capture.test.ms` "a canceled file input answers canceled, and a camera pick
  asks the input to capture" fails with `timed out waiting for the camera input` in every run on m1m (6 of 6)
  (msc `02029f04dc4`), on `main` `fd3f0e7d` as on wt/live-update:
  `run-remote.sh --mac --host m1m -- bash tests/browser/run.sh tests/browser/capture.test.ms`. Not traced.

- **OPEN 2026-11-08 — `style={c ? [a, b] : [d, e]}` on an RN component does not type-check.**
  `msc check` reports `Type '… | …[]' is not assignable to type 'Style'`: the element macro wraps
  `layerStyles` only around an array literal written directly as the prop
  (`src/macros/ui/element.ms:1313`), not around arrays inside a conditional. RN accepts any style
  prop expression. Met in `tests/platform/nativeElementMotion.test.ms` (class `Contested`), written as
  two returns instead. The fix is in `element.ms`, which needs the person's yes.
- **OPEN 2026-10-29 — the Void host ignores a View's `transform` style.** `applyPaint` in
  `src/platform/void/host.ms` reads opacity, zIndex, background and box style, and nothing reads
  `Style.transform`, so `transform: "translateX(40px)"` leaves the scene node's `local().x` at its
  layout position. Measured on `wt/animation` with a View whose style reads a motion signal: the
  signal reached 40 and the node stayed at x 0 (the test was in `de6593cf`
  `tests/motion/neonVoid.test.ms` "a translateX track moves the View's Void scene node"; it was
  taken out so the suite stays green). The native host's parser `nativeTransform`
  (`src/platform/native/contract.ms`) is the grammar to reuse; a fix also has to choose the pivot
  (React Native transforms about the centre), add the translation to Yoga's position rather than
  replace it, and keep hit-testing and `measureInWindow` in step.
- **OPEN 2026-10-19 — the Android apis and catalog lanes are red on main.** Emulator `emulator-5554`
  (Pixel 9 Pro AVD, headless, launcher force-stopped first), `ANDROID_SERIAL=emulator-5554 sh tests/android/lane.sh
  examples/<app> dev.neon.<App> tests/android/<app>.py`: apis prints `'Neon APIs' never appeared; texts []`, catalog
  prints `timed out waiting for 12 products; texts ['Catalog', 'Search products', 'Offline', 'Loading products']`. Same
  on main 76d8efa1 and on 1e1b8dc4; the emulator reaches 8.8.8.8, so catalog's `Offline` is not the host network. media
  and svg pass in the same run. Not diagnosed.
- **OPEN 2026-10-29 — `examples/macosNative/ionMeasure.ms --check` is red on main.** `MAC_ONLY=1 msc build
  examples/macosNative/ionMeasure.ms --output=/tmp/ionMeasureMain && /tmp/ionMeasureMain --check` on main ec79ab7b
  prints three FAILs: `disposal ran: false`, `window query after unmount answers zeros: 200,200,20,20, want 0,0,0,0`,
  `layout query after unmount calls onFail: unexpected bounds 200,200,20,20`. The other `ion*.ms --check` examples pass;
  `tests/run.sh` does not run it. Not diagnosed.
- **OPEN 2026-10-30 — a second native window (`mountNativeRoot`, `mountNativeWindow`) has unproven corners.**
  - Modal and Alert opened from the panel: which window they appear over is not run.
  - Accessibility, wheel and measure inside the panel are not run.
  - Text measure falls back to the main screen's width (`niScreenWidth()` in `src/platform/native/host.ms`, the
    measure fallbacks near lines 494, 565 and 993), so panel text wider than the panel is measured against the screen.
  - `tests/platform/nativeMultiRoot.test.ms` "a press in flight in the main window survives the panel's dispose"
    stays green when the panel's dispose resets press state, so it pins nothing; a probe that reads only
    `pressOwnerTag` is owed.
  - App services run again on every `createNativeHost()` and never on `mountNativeRoot`.
  Lightcube's launcher (summon, typing, outside click, Escape) was run on the real app on 2026-10-29 and uses none
  of these.
- **OPEN 2026-10-20 — the size check of `tests/apps/run.sh` measures the checkout's path.** The JS
  bundle's mangled names carry the source path, so the same tree measures a different size in a
  worktree than in the main checkout. `msc build --target=js tests/apps/bundlePlainApp.ms` at Neon
  `c7230e4a`, msc `807d96ef7`: 806041 bytes in `/Users/le/metascript/neon`, 891932 bytes in an export
  under `~/metascript/.scratch/neon-solid2/mainC72/neon`. A budget set in one checkout fails or
  passes in another for no change in the code. Native sizes move too: main `ccfd0c15`, msc `38009de37`,
  measures `bundleMacosApp` 2000484 bytes in `neon-wt-rn-navigation-prod` (8 over its budget 2000476) and
  2000452 in `neon-wt-rn-navigation-prod-lane-c`.
- **OPEN 2026-10-26 — the size budgets are red on msc 32b8ce353.** The compiler grew every bundle:
  `bundleTerminalApp` 558428 → 831184, `bundleMacosApp` 2012336 → 2336432, `bundlePlainApp` 734277 →
  768568 on web-train-3 between the msc before and 32b8ce353; main ea4a6977 measures terminal 831176,
  8 bytes under web-train-3. 131072 bytes of it are the actor pid table in an app with no actor. The
  budgets stay until the compiler card `2026-10-26-terminal-app-links-actor-pid-table-and-grew-200kb.md`
  is answered, since terminal size is the deliverable.

- **OPEN 2026-10-27 — the iPhone booking form keeps its check-in date.** `ControlsUITests.testBookingForm`
  (`IOS_DEVICE=<udid> tests/ios/iphone.sh ControlsUITests:controls`, iPhone 13 Pro, iOS 27.0.1) fails
  after the date step's "OK": "expected check-in … to contain 2026-10-24; it reads check-in 2026-10-09 at
  15:00". Red on an export of main a3cf1463 and on `wt/rn-components` alike, msc 32b8ce353; the form moved
  onto neon-ui's controls in 4857e536. Not traced. The steps after it (the accessibility value, hidden and
  adjustable checks of `wt/rn-components`) do not run until it is green.

- **OPEN 2026-10-15 — `<For key>` keeps showing the old item when a new object arrives under the same key.**
  `<For each={rows()} key={(r: Keyed): number => r.id}>{row}</For>` over `[{id:1,label:"a"},{id:2,label:"b"}]`,
  then `setRows([{id:2,label:"b2"},{id:1,label:"a2"}])`, prints `<ul><li>b</li><li>a</li></ul>`:
  the rows reorder and keep the labels they were built with. Measured with `msc test` and
  `msc test --target=js` on msc v0.3.4 `15b93cbba` over a copy of main `c68683d` `src`. The row receives
  the raw item and is reused by key (`src/macros/ui/flow.ms` `For`, `src/core/array.ms` `mapArrayKeyed`);
  `tests/render/flow.test.ms` checks only the order. `ForList` passes an `Accessor<T>` row and stays
  current (`tests/render/forList.test.ms`), as Solid 2.0's `For keyed={fn}` does. The fix changes the row
  type in `src/macros/ui/element.ms`, a contract that needs a yes before it changes.

- **OPEN 2026-10-15 — a server render writes a caught error's message into the page.**
  `<ErrorBoundary fallback={(err: Error, reset: () => void): NeonNode => <p>{err.message}</p>}>` around a
  component that throws `new Error("db password=hunter2 at 10.0.0.5")` renders
  `<p>db password=hunter2 at 10.0.0.5</p><!----><!---->` through `renderToString` on C, `--target=js` and
  `-d:server` (msc v0.3.4 `15b93cbba`, copy of main `c68683d` `src`). The boundary hands its fallback the
  thrown `Error` on the server as on the client (`src/macros/ui/flow.ms` `ErrorBoundary`). Solid 1.x leaks
  the same way (solid issue #3468); Solid 2.0 replaces the error with a generic "Internal Server Error"
  before the fallback renders outside a dev build and serializes that same record for hydrate
  (`~/projects/solid-next` `84dada77`, `documentation/solid-2.0/12-ssr-http.md:139-145`).

- **OPEN 2026-10-15 — a read inside `runWithOwner` subscribes the effect that called it.**
  `createRenderEffect(() => { runs += 1; runWithOwner(owner, (): number => a()); })`, then `setA(1)`,
  prints `runs 2` on C and `--target=js` (msc v0.3.4 `15b93cbba`, copy of main `c68683d` `src`).
  `runWithOwner` (`src/core/owner.ms`) swaps the owner and keeps the listener; Solid 1.x
  (`~/projects/solid` `25138e1c`, `reactive/signal.ts:1055-1059`) and 2.0 clear the listener, so the
  same program runs the effect once.

- **OPEN 2026-10-15 — an effect that feeds itself stops without an error.**
  `createRenderEffect(() => { const v = n(); if (v < 3000000) { setN(v + 1); } })` leaves `n` at
  `1000001` and throws nothing, on C and `--target=js` (same build and copy). `runQueue`
  (`src/core/runtime.ms`) leaves its loop at 1 000 000 passes with work still queued; Solid 2.0
  throws at 100 000 (`~/projects/solid-next` `84dada77`, `packages/signals/src/core/scheduler.ts:1309-1315`).

- **PARKED — detached raw subtree rollback.** Site: `src/components/scene2d.ms`
  `renderNode` detached-root catch; pin: `tests/render/scene2dOrder.test.ms`
  "failed detached raw subtree releases mounted UI wrappers and Yoga state".
  Owner card: `~/metascript/.inbox/compiler/2026-10-08-navigation-generic-closure-flow-check-timeout.md`.
  Intended descendant cleanup remains unverified WIP; no source-shape workaround.

- **OPEN 2026-10-08 — a component without props cannot be a JSX tag.** `function Tally():
  NeonNode { return <p>t</p>; }` used as `<Tally />` stops `msc run` (msc `99a851d7`, C) with
  `Argument type mismatch in 'createComponent' arg 0: got function, expected function`: every
  capitalized tag lowers to `createComponent<P>(Comp: (props: P) => NeonNode, props: P)`
  (`src/render/component.ms` `createComponent`), which takes a one-parameter function. Examples
  mount such a component by calling it (`App()` in `examples/voidWindow.ms`). The fix is in
  `src/macros/ui/element.ms`, a contract that needs a yes before it changes.

- **OPEN 2026-10-13 — a context whose value type is an accessor cannot be given one.** With
  `createContext<Accessor<string>>()` and `const [place] = createSignal("a")`,
  `<Here value={place}>` stops at the checker: `Type 'string' is not
  assignable to type 'Accessor<Accessor<string>>'` (re-measured 2026-10-16 on msc v0.3.4
  `cb45fe201` with `msc test` on C, at the tip of `wt/neon-solid2`). The element macro reads an accessor in a
  prop position as a reactive expression of its result, so `value` is offered a `string`; the
  message names neither the rule nor the way out. `useContext` returns the value as it was
  when the reader mounted, so a signal has to travel inside the value: as a field
  (`value={{ here: place }}`, pinned by `tests/render/context.test.ms`) or as an arrow with
  `T = () => string`. Found by Geass (`web/src/docs.ms`, the current docs page). Solid passes
  the accessor itself.

- **OPEN 2026-10-13 — `tests/platform/nativeWidgets.test.ms` reads the Collapsible before it has finished opening.**
  The native cell loops the UI for 400 ms of wall time after `setCollapsed(false)` on a 64 ms
  animation and then asserts `box === 120`; some runs stop at `the box opened: 118`. Measured
  with `msc test tests/platform/nativeWidgets.test.ms` on msc v0.3.2 `ea7ae4d17`: an export of
  main `eb16a9c` failed 1 of 8 runs at load 8; `wt/rn-navigation-prod` at `1d775db` failed 2 of 3
  right after a full gate and 0 of 8 afterwards; in the gate on `70b1387` (load above 20) the
  cell was red. The last frame of the animation is not guaranteed inside a wall-clock window,
  so the cell is red by timing, on main and on a branch alike. Not yet traced to whether the
  animation driver drops its final frame or the test should wait for the end event.
  On 2026-10-25, msc v0.3.4 `00bcf1a39`, load 24–35: an export of main `b7ed4537` failed 2 of 5 runs
  (`118`, `0`), `wt/rn-components` 0 of 5, and the full gate on `637c8879` red with `118`.

- **OPEN 2026-10-13 — `ActivityIndicator color` never reaches the element.** `writeControlAttr`
  sets `el.style.color`, and the colour is gone after the mount (not traced to the write that
  clears it; the style the component always passes is the suspect): in `tests/browser/ssrMarkup.test.ms` the DOM
  host builds `style="justify-content: center; align-items: center; width: 36px; height: 36px;"`
  for `<ActivityIndicator color="#c00" size="large" />`. The server writes the same, so the two
  agree, and the colour is lost on both until this is fixed in `src/platform/browser/dom.jms`
  (for example a class per colour, as `hitSlop` does).

- **OPEN 2026-10-07 — a raw tag with an `Accessor<boolean> | null` attribute dies on C.** In
  `probe/apps/boolAttr.ms` (`wt/rn-apps`), `function Tag(props: { on?: Accessor<boolean> | null })`
  returning `element(<text accessible={props.on}>hi</text>)`, mounted as `<Tag on={true} />` on
  `mockHost()`, `msc run` exits 133 (`EXC_BREAKPOINT` in `mfm_free`, a double free) and prints
  nothing; the same shape with `Accessor<string> | null` prints the attribute. `Text` and
  `Pressable` therefore pass `accessible` as an `Accessor<string>` (`accessibleText` in
  `src/components/primitives.ms`). Not reduced to the macro or the compiler yet.

- **OPEN 2026-10-03 — Android: the list examples' `offset` label draws "offset" without its
  number.** Seen on the Seeker in the `list-pressed.png` screenshot that `tests/android/list.py`
  writes, in two runs: 15:40, before `c12ed39`, and 16:25, after it. In the same runs the
  `uiautomator` dump reads the label as `offset 1577`, so the `TextView` holds the full text and
  only its drawn width is short. The label is a `Text` with `fontSize: 16` whose text grows on every
  scroll (`examples/components/scrollList.ms`). Not investigated.

- **OPEN 2026-10-03 — Android: on a fast hand swipe, rows entering the screen first draw small
  text, then the styled size** (the person's report, Seeker, FlatList build of 16:25). Not
  reproduced by machine: two screen recordings of `adb shell input swipe 600 2300 600 700 40` and
  `… 600 2500 600 300 15` flings (355 and 252 frames) were scanned for the height of every bright
  text run in the label column, and every run measured the 37 px median. `hostElement`
  (`src/render/node.ms`) binds the style, a render effect (`bindStyleAll`, `src/render/bind.ms`), before it
  mounts the children, so `setStyle` runs before the row's label exists, and `niTextCreate`
  starts a label at 17 sp, so a late style is ruled out. Next: record the screen while a hand
  swipe reproduces it.

- **OPEN 2026-09-26 — Android: the first landscape can lay the app out under the display
  cutout.** Neon's host: `Java_dev_metascript_app_NativeApp_resize` in
  `src/platform/android/bridge.c` reads `getRootWindowInsets` when Ion's bootstrap forwards a new
  size and places the container once. In 1 of 3 runs of `bash tests/android/run.sh` on 2026-09-26
  (the first after install; `docs/ANDROID.md` §9) the first landscape centred the title on the
  full 2856 px, `[1242,228][1614,309]`, instead of on the visible frame `(156,156;2856,1208)`,
  `[1320,228][1692,309]`. Again on 2026-09-27 (Neon `4e33c9e`, msc `013853dd`, Ion `4198106`, the
  first run after install): first landscape `[1242,228][1614,309]`, the landscape after the press
  `[1320,228][1692,309]`. Not seen on the Seeker on 2026-09-30 (`docs/ANDROID.md` §10, the first
  landscape of a fresh process but not the first run after install): the title was centred on the
  visible frame `(78,110;2670,1128)`, `[1188,182][1560,263]`. The lane stays green because
  centred text still lies inside the frame: it checks text bounds, not the container's frame, so nothing shows this yet. Assumed, not
  measured: the new insets reach the view after the resize, and nothing re-places the container
  when they change.

- **OPEN 2026-09-26 — the gate's macro lane: `tests/macros/mapNamedRowRejected.ms` is rejected
  with another message.** `bash tests/macros/run.sh` prints `FAIL
  tests/macros/mapNamedRowRejected.ms: rejected for another reason`: the element macro now refuses
  `.map(row)` with its own "a .map row that takes an index is written <For each={xs}>…" before the
  checker's `Argument type mismatch in 'map' arg 0`, which `run.sh` pins. The program is still
  rejected. Measured on an export of main `ecfbcc7` with msc `227ebc34`, and again on an export of
  main `4e33c9e` with msc `013853dd` (2026-09-30); `2f306532` reported the macro lane ok. The pinned message is part of the JSX contract (`CLAUDE.md`), so changing it needs a
  yes.

- **OPEN 2026-10-21 — the gate's Chrome lane: 10 cases red on main, cause not pinned.**
  `tests/browser/run.sh` fails animated (Animated.View across frames, LayoutAnimation.configureNext;
  both green in Chrome on `wt/animation-one` after the Pulse rebuild, 2026-11-01),
  booking (1), dom (the three onLayout cases), pageScroll (offset/range, range after a resize) and
  scrollView (onScroll payload, paging); scrollView minIndexForVisible and sectionList (1) are red in some runs
  (minIndexForVisible: 2 of 3 runs of `wt/inbox-unpark` `824c5273`, msc `6ddf45298`, 2026-10-21). Measured red on an export of main `b84bc3d5` and in the gate of
  `wt/void-area` `f8a1b315`, Chrome 155.0.8059.85 (installed 2026-10-20), msc `dcfd89f2b`, at loads 13 to 67
  (logs `~/metascript/.scratch/neon-solid2/coreClasses/browserAB/`). In a bare page Chrome 155 holds
  `requestAnimationFrame` while an inline module script's top-level await is pending (0 frames in 500 ms against 30),
  and the test page awaits `import("./_test/main.js")`, whose `main.js` awaits `run([...])`. A page with no
  top-level await still showed no frame in its first 500 ms, so this does not yet explain the reds.

- **OPEN 2026-09-26 — the gate's Chrome lane finds no bundle.** `tests/browser/run.sh` prints
  `COMPILE FAILED — no test bundle emitted at tests/browser/out/debug/_test/main.js`: on msc
  `227ebc34` (macOS) `msc test --target=js tests/browser/dom.test.ms` writes
  `out/debug/_test/main.js` under the working directory, the checkout root, not beside the test
  file where `run.sh` reads it. Measured on an export of main `ecfbcc7`, and again on an export of
  main `4e33c9e` with msc `013853dd` (2026-09-30); the Windows run on `2f306532` found it beside the
  test file. Not yet known whether msc moved it on purpose.

- **OPEN 2026-10-07 — the Ion window host builds on Windows only.** Void exports its embed view
  (`embedRegister`, `viewCreate` in `void/src/host/gpu.ms`) only under `windows || ios || android`,
  so `src/platform/ion/window.ms` cannot build on macOS or Linux whatever Neon does. On Windows it
  builds and runs again. Measured 2026-10-13 with `examples/voidWindow.ms` on void `5dbcb662` and
  ion `7463096`, at 96 DPI, driven by window messages posted to the Ion window: three clicks logged
  `press count=3`; `ab cd`, Backspace and Enter logged each `changetext` and `submit "ab c"`; a
  resize from 624×321 to 884×461 re-ran `onLayout` (header 576 → 836 wide); closing the window
  exits 0. Re-measured 2026-10-15 after the move to Ion's window-content API (ion `b8d739d`, void `640ed0ea`,
  msc `9cf5708c`, 96 DPI, same driver): the same log, `layout header 576x32` then `836x32` for a resize
  from 624×321 to 884×461, exit 0, and the background, button and field colours read back from
  `PrintWindow` at the start, after typing and after the resize. Not run: an IME, a DPI change.
  `tests/run.sh` builds the example on a Windows host and skips it by name elsewhere.

- **PARKED 2026-11-15 — a guest `<Show>` that flips fails in the Raiser VM.** Not Neon's: `createMemo<T>`
  wraps its compute in a lambda taking `prev: T | null` (`src/core/memo.ms:209`), and for a scalar `T` the
  VM refuses the first recompute with `internal: register R5 of $lifted_createMemo_3mlvpj__boolean_33 is Ref,
  got Bool`; `Show` holds a `createMemo<boolean>`. Reduced without Neon in card
  `~/metascript/.inbox/compiler/2026-11-15-raiser-a-t-or-null-parameter-of-a-generic-lambda-refuses-a-scalar.md`.
  Parked at `tests/platform/raiserShowPlace.parked.ms`; the place's removal notice is proven through `<For>`
  in `tests/platform/raiserBridge.test.ms` meanwhile.

- **PARKED 2026-10-19 — the sokol canvas under `-d:voidGlCore` draws every frame.** Not Neon's: Void's
  `bridgeWin.c` `_frame` asks `sapp_skip_present()` for a frame that drew nothing, and sokol_app honours it only
  in `_sapp_d3d11_present` (`void/deps/sokol/sokol_app.h:9128`); the WGL swap presents regardless, so a skipped
  frame would flip between the last two drawn frames. Read from source, not measured on GL. Parked at
  `src/platform/sokol/canvas.ms` `skippedFrameKeepsPicture`, false off D3D11 and the web. Note
  `~/metascript/.inbox/void/2026-10-19-gl-core-skip-present.md`.

- **PARKED 2026-10-15 — `tests/platform/voidInput.test.ms` aborts on C.** Not Neon's: after `default font
  assets/font.ttf did not load`, the native run panics with signal 6 in Void `wrapText`
  (`void/src/void2d/textLayout.ms:1366`), the empty-slice-to-`Span` case of compiler card
  `~/metascript/.inbox/compiler/2026-10-16-empty-array-range-slice-null-payload.md`. It arrived with
  the origin commits pulled at `4718a2f`, and it is red on `fb2285e` alone. Measured by the navigation session's gate on
  `1ad74a7`, msc `15b93cbba` (`~/metascript/.wt/artifacts/rn-navigation-prod/gate-navmodels-fb2285e/gate.log`).
  2026-10-18, Void `215c3e2`, msc `9029133ef`, an export of main `9c3c659`: no abort any more, 342 pass and 2 fail,
  "the rect follows the signal: 23" (`voidInput.test.ms` imeRect cell) and "after the ops only the pushed row's label
  is new: 0" (the 60-row ForList scroll cell). Not traced to Neon or Void yet.

- **PARKED 2026-10-15 — `tests/platform/ionAudio.test.ms` cannot resolve Ion's audio module on this machine.**
  Not Neon's: native `Cannot resolve module '../../../../ion/src/audio'`, because local Ion main `1b3d40c`
  lacks the audio API, which is on Ion origin `a853b2e`. Ion note
  `~/metascript/.inbox/ion/2026-10-15-local-main-diverged-from-window-content.md`. Same gate log as the row above.

- **PARKED 2026-10-20 — a function-valued store field reads back as a proxy.** Not Neon's: the store
  wraps a field when `isObject<V>()`, which std/typetraits answers `true` for a function and a class,
  and calling the resulting `Proxy` passes the checker. `tests/core/storeFunctionField.parked.ms` does
  not compile. Cards `~/metascript/.inbox/compiler/2026-10-20-typetraits-cannot-tell-a-plain-record-from-a-function-or-a-class.md`
  and `2026-10-20-calling-a-proxy-of-a-function-passes-the-checker.md`.
- **PARKED 2026-10-20 — one array under two store keys is two stores.** Not Neon's: `StoreRoot.targets`
  is a type-erased `Map<unknown, ChildBase>`, and `unknown` holds no array by design (LANG.md
  §`unknown`), so `StoreTraps.child` finds a nested array by its position, not by the array itself as it
  does a record. A typed `Map<V[], …>` keys an array by identity since msc `dcfd89f2b`, but neither a
  generic static nor an `instanceof` of a generic instance can reach one per element type from the
  root. `tests/core/storeArrayIdentity.parked.ms` fails (`seen: 1`, msc `e6f2ba041`). It waits on the
  same erased lookup as the row below: design card
  `~/metascript/.inbox/compiler/2026-10-20-design-a-weak-map-keyed-by-object-identity.md`.
- **PARKED 2026-10-20 — a store keeps every record it has served until the store is dropped.** Not
  Neon's: std has no `WeakMap`, so `StoreRoot.targets` is a strong `Map`. Design card
  `~/metascript/.inbox/compiler/2026-10-20-design-a-weak-map-keyed-by-object-identity.md`.
- **PARKED 2026-10-24 — a store setter's or a derive's returned value is dropped.** Not Neon's: Solid 2.0
  types the callback `(draft: T) => T | void` (`packages/signals/src/store/types.ts:27`), and msc
  `6b8655024` refuses `T | void` at the declaration, while `T | null` refuses a callback that only
  writes the draft (`lacks an ending return statement`). The callback stays `(draft) => void`, so
  `setStore(() => next)`, `createStore(() => next, seed)` and `createProjection(() => next, seed)`
  compile and ignore `next`. `tests/core/storeDerivedReturn.parked.ms` fails `first` on C. Design card
  `~/metascript/.inbox/compiler/2026-10-15-void-member-of-a-union-passes-the-checker-and-dies-at-clang.md`.
- **PARKED 2026-10-24 — a callback array method on a draft or store of records does not compile.** Not
  Neon's: std's trap steps type the element as the array's `E` (`ProxyGet<E, H>`,
  `std/core/proxy/index.ms:97`), so a handler whose `get` returns the wrapped `Draft<E>` is refused at
  `draft.findIndex(…)` (`Type 'Proxy<Todo, DraftTraps<Todo>>' is not assignable to type 'Todo'`, msc
  `6b8655024`). `tests/core/storeDraftArrayCallback.parked.ms` does not compile. Card `~/metascript/.inbox/compiler/2026-10-24-proxy-array-callback-receives-the-raw-element-not-the-wrapped-one.md`.
- **PARKED 2026-10-24 — `snapshot(state.user)` with `T` inferred does not build.** Not Neon's: a proxy
  member access passed straight to a generic parameter never instantiates the handler's `get` (C:
  `passing 'Doc' to parameter of incompatible type 'void *'`, msc `6b8655024`); a held local or
  `snapshot<User>(…)` builds. `tests/core/storeSnapshotArgument.parked.ms` does not compile. Card
  `~/metascript/.inbox/compiler/2026-10-24-generic-call-with-an-inferred-proxy-argument-never-instantiates-get.md`.
- **PARKED 2026-10-11 — `tests/render/flatList.test.ms` and `tests/components/flutterListsApp.test.ms` do not compile.**
  Not Neon's: an array-destructured local of an arrow passed as a JSX attribute
  (`const [focused, setFocused] = createSignal<boolean>(false)` in a `renderItem`) is refused as
  `a local of another function` when an element macro nested in that arrow reads it, and the
  explicit type argument as `Wrong number of type arguments … expected 0, got 1`
  (`moved<Song>(…)` in `examples/components/flutterLists.ms`). Native and JS, on the compiler built
  from recompiler origin `f421de59` alone and on `89005562`, with Neon at origin `1b7ce77`. Card
  `~/metascript/.inbox/compiler/2026-10-11-destructured-local-in-attribute-arrow-read-by-nested-macro.md`.
  `bash tests/ios/run.sh` stops at `build-flatlist` on it (`examples/components/bigList.ms:117`, msc
  `807d96ef7`, 2026-10-20), after the counter and list apps generate and build.
  The type-argument half is now card
  `~/metascript/.inbox/compiler/2026-11-01-explicit-type-argument-in-a-jsx-attribute-arrow-is-refused.md`
  (open; red again on msc `b0f951fdd31`, 2026-12-07).
  Parked at those two files.

- **PARKED 2026-09-21 — `setX(v)` with a local `number` is silently dropped on native.** Not Neon's: a
  value argument to a union parameter (`Setter<T> = (v: T | ((prev: T) => T)) => void`) is passed by raw
  address on the C backend, so the callee reads the union tag out of the double's bits. `msc run
  probe/m/setterLocalArg.ms` prints `local want 6 got 0` through neon's own `createSignal`, while a
  literal and a parameter argument are correct and `--target=js` is correct everywhere; `string` is
  correct through `createSignal` and an error in the standalone probe. Card, four repros and the
  controls: `~/metascript/.inbox/compiler/2026-09-21-value-into-a-union-parameter-passes-the-raw-address.md`.
  Parked at `src/core/list.ms` and `src/render/listRegion.ms`, whose version cell and per-row value cell
  are `Signal<T>` fields with `.get()` / `.set()` — the class method takes a plain `T` and is correct —
  instead of the `[Accessor, Setter]` pair every other module takes from `createSignal`.

- **PARKED 2026-09-21 — a helper returning `HostNode | null` called from a generic region function
  segfaults on native.** Not Neon's: an `unknown | null` value returned by a call is mis-represented when
  the CALLER is generic; two byte-identical bodies differ only by `<T>` and only the generic one crashes
  (`msc run probe/m/nullableUnknownReturnInGeneric.ms`, JS correct). Reading the field inline is correct,
  hoisting the callee out of the generic is not enough. Card with the ten-row matrix of what flips it:
  `~/metascript/.inbox/compiler/2026-09-21-nullable-unknown-return-value-in-a-generic-caller.md`.
  Parked at `src/render/listRegion.ms`, where every step takes a `Region<Item>` object and the anchor is
  read through `anchorAt<Item>(g, i)` of the same instantiation.

- **PARKED 2026-09-17 (one-NeonNode arc) — flow lowering does not cover `||`, `??` or
  `.map(namedFn)`.** Only `&&`, the ternary and `.map(arrow)` are lowered (`lowerFlowTree` in
  `element.ms`). Measured 2026-09-19 on msc v0.2.55 (`bce99dbf`), each form on its own:
  - `{xs.map(namedRow)}` — ✅ CLOSED 2026-09-20 as a rule, not a feature. The person ruled 2026-09-19
    that a callback which does not fit `map` is an error, arrow or named; recompiler `76a6a9bd` +
    `0b283fd4` (installed `7f80b93b`) closed the hole that let the arrow through. A For row takes an
    `Accessor<number>` index, which is never `map`'s callback, so `.map` lowers only a row WITHOUT an
    index (`preludeFlow.test.ms`); a row with an index, `number` or `Accessor`, arrow or named, is
    refused and pointed at `<For>` (`3af6f81`: "a .map row that takes an index is written
    <For each={xs}>…"; before it, a `number` index failed as "Type 'function' is not assignable to type
    'function' for field 'children'"). Measured 2026-09-20 under that commit: a `number` index compiles
    for `map` and only the macro message stops it, an `Accessor<number>` index collects both that message
    and the checker's "Argument type mismatch in 'map' arg 0" — so ONE fixture, the `number` one, pins the
    rule. Permanent rejection fixtures: `tests/macros/mapIndexRowRejected.ms`,
    `tests/macros/mapNamedRowRejected.ms`. A function-typed value is a row and a raw component child,
    so `<For each={xs()}>{namedRow}</For>` works (`flow.test.ms` "For takes a named row function as its
    child"). A named row that ignores the index waits on the design card
    `…/2026-09-19-named-function-with-fewer-params-rejected.md`.
  - `{ready() || <i>wait</i>}` — "JSX expression must be consumed by a macro". The left arm is a VALUE
    that renders when truthy (a string, a node; a `true` renders nothing), so the lowering is
    `<Show when={a} fallback={<X/>}>{a}</Show>` and needs a boolean / nullable value as a child:
    PARKED with ROADMAP Next 7 on
    `~/metascript/.inbox/compiler/2026-09-19-design-typed-slots-value-read-and-text-coercion.md`
    (the user ruled 2026-09-19 that `null` and `boolean` children come from that design, not from a
    Neon patch). No boolean-only shortcut is added meanwhile.
  - `{maybe ?? <i>none</i>}` with `maybe: NeonNode | null` — ✅ CLOSED 2026-09-19 (`c1920fa`) through
    `element(<jsx/>)`: it lowers to `<Show when={maybe !== null} fallback={<X/>}>{maybe}</Show>`, the
    nullable node mounts through the new `NeonNode | null` child (`5291f67`); a reactive left arm is
    rejected with the "picked by a reactive condition" message. Pinned by `flow.test.ms`
    "a ?? <X/> child mounts the node when present and the JSX arm when null" (element arm and fragment
    arm; `msc test tests/render/flow.test.ms` rc=0 on C and `--target=js`). In bare JSX too since
    2026-09-20: `preludeFlow.test.ms` "bare JSX lowers ?? over a nullable node".
- **PARKED 2026-09-17 (one-NeonNode arc) — `isAccessorTyped` ~~exists twice (`element.ms`,
  `direct.ms`) and~~ matches neither a type alias of `Accessor<T>` nor `Accessor<T> | null`.** The
  duplicate is ✅ CLOSED 2026-09-19 by the macro merge (`direct.ms` is gone;
  `grep -rn "function isAccessorTyped" src` prints one line, `element.ms`). The alias and nullable
  arms stay PARKED on the compiler: how a macro asks for a type is part of
  `~/metascript/.inbox/compiler/2026-09-19-design-typed-slots-value-read-and-text-coercion.md`
  (ROADMAP Next 7); no Neon-side name matching is added meanwhile. Measured again 2026-10-03 on msc
  `e5e932d0`: `function Card(props: { style?: Accessor<Style> | null }) { return <View style={props.style} />; }`
  fails with `Type 'Accessor<Style> | null' is not assignable to type 'Style'`; with `style: Accessor<Style>` it
  passes. A wrapper component cannot forward an optional style through JSX. Site parked on it:
  `src/components/flatList.ms` builds its `ScrollView` by a direct call.
## §7 — Small debts of Neon itself

A compiler debt is not one of these: the twelve this section used to carry moved to
`~/metascript/.inbox/compiler/2026-09-20-neon-bugs-md-compiler-rows-handover.md` on 2026-09-20.

- **Neon `probe/` housekeeping** — `macro_disambig` / `macro_lenval` still assert the formerly-WRONG
  values (deliberate RED bracket-tests); `macro_narrow` N1 is red BY DESIGN (Nhịp-2 marker). Rewrite
  truth-only or delete at leisure, but do not read them as failures.
- **An error in a guest 3D node's effect halts the host's reactivity.** A guest 3D node is mounted by the host
  (`src/platform/raiser/scene3dHost.ms`). An error its mount throws reaches the guest program's `onError`, because
  the guest call fails. An error a host effect throws later stays uncaught: a guest `<Label3D fontFamily="Nope">`
  logs `[REACTIVITY_HALTED]` on the host while its message still reaches `onError` (tests/device/raiserMesh,
  2026-12-11), and in an editor that halts the editor. Fix in Neon: mount each guest scene node under a
  `createErrorBoundary` (Solid 2.0's error channel) whose fallback hands the error to the program's `onError`, as
  text nodes' `routeErrors` does for font errors.
- **A Scene2D/Scene3D inside a clipping View draws unclipped.** The layer draws between the
  content's segments (`src/platform/void/windowHost.ms` `drawArea`), and Void does not clip a layer
  drawn there by the content's clips (Void `docs/VOID2D.md`, layer slots). Flutter wraps such a
  layer in a composited clip (`rendering/object.dart` `pushClipRect`). So a Scene2D in an
  `overflow: "hidden"` View or a ScrollView spills past it. Before this change every layer drew
  under the whole content, also unclipped. Fix in Neon: give the layer the clip of its slot's
  clipping ancestors.
