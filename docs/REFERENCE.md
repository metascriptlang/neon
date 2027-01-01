# REFERENCE — where Neon departs from Solid and React on purpose

Neon's base is Solid 2.0 (`~/projects/solid-next` at `84dada77`): reactivity, control flow, async,
stores and rendering take Solid's mechanism as it is. The component and event surface is React
Native's (`~/projects/react-native` at `693e9628e8c`; React `~/projects/react` at `71f7255`). This
file answers "does Neon do what Solid does here, and if not, why?", one entry per departure. The
mechanism itself is read in the reference and in our source at the pointers.

**When an entry is written.** Neon departs only where its way is better or fits MetaScript better
(C has no GC and no `Proxy`; the checker can refuse at compile time what Solid warns about at run
time), and the entry is written after the person approves the departure, because every later
session reads an entry as permission. Emitted code that differs while every program keeps its
result is not a departure and gets no entry. A difference nobody chose is a bug, for `BUGS.md` or
a compiler card.

**How to look up.** `grep -n '^### ' docs/REFERENCE.md` lists the entries; a source comment cites
one by ID (`REFERENCE RD-2`). IDs are permanent: a new entry takes the next free number of its
section, an entry whose verdict changes keeps its ID, a removed entry leaves its number unused.

**Entry fields.** Verdict · Solid / React / RN / R3F (file:line and symbol, at the commits above) · MS
(symbol and path) · Why · Don't (a wrong turn already taken) · Pin (tests that go red) · Checked
(date; read or measured).

**Verdicts.** `DIVERGE-INTENTIONAL`: Neon has its own mechanism or surface where Solid has one.
`FOLLOWS-RN`: Solid's surface is replaced by React Native's. `FOLLOWS-R3F`: inside a Void area, where Solid
and React Native have no 3D surface, Neon takes React Three Fiber's (`~/projects/react-three-fiber`
at `d604b18`); an entry there names it in an **R3F** field.

| Section | IDs | Scope |
|---|---|---|
| Surface | SF-* | tags, events, refs: what React Native decides |
| Props | PR-* | the props object, spread, children |
| Reactivity | SR-* | signals, reads, errors |
| Render | RD-* | JSX lowering, refs, hosts, hydration |

## Surface

### SF-1 · The component and event vocabulary is React Native's

- **Verdict:** FOLLOWS-RN
- **Solid:** lowercase HTML tags and `onClick` (`packages/solid/CHEATSHEET.md:463`)
- **RN:** `TextInput` `onChangeText?: (text: string)` (`packages/react-native/Libraries/Components/TextInput/TextInput.flow.js:823`); `Pressable` `onPress`
- **MS:** `View`, `Text`, `TextInput`, `Pressable` in `src/components/primitives.ms`; each host maps the universal tag in its own `createElement` (the DOM through `htmlTagFor`, `src/render/node.ms`)
- **Why:** Neon is mobile-first and renders to hosts that have no HTML, so one vocabulary has to mean the same thing on every host (the person, 2026-09-03).
- **Checked:** 2026-10-16, read.

### SF-2 · Refs run innermost first, as in React

- **Verdict:** FOLLOWS-RN
- **Solid:** a ref runs after the element's attributes and before its children (dom-expressions `dom-next`, `packages/babel-plugin-jsx/src/dom/element.ts`, the `ref` branch of the attribute loop)
- **React:** `commitAttachRef` (`packages/react-reconciler/src/ReactFiberCommitEffects.js:756`), in the commit's layout pass, a child's ref before its parent's
- **MS:** `setupRefCall` in `src/macros/ui/element.ms`
- **Why:** `ref` belongs to the component and event surface.
- **Checked:** 2026-10-16: `commitAttachRef` located; the Solid order and React's traversal order are carried over from `docs/SOLID.md`, not re-read.

### SF-3 · `fontFamily` is a CSS family list, not one family name

- **Verdict:** DIVERGE-INTENTIONAL
- **RN:** one family name, looked up whole (`packages/react-native/React/Views/RCTFont.mm:166` `fontNamesForFamilyName`); fallback is left to the platform text stack
- **MS:** `familyFont` in `src/platform/void/host.ms` splits the list into void2d `Font.family` and `Font.fallbacks`; the DOM host passes the string to CSS unchanged; the native hosts refuse a list by name
- **Why:** the Void host owns its text stack, so the author needs a way to name fallback families, as CSS `font-family`, Flutter `fontFamilyFallback` (`packages/flutter/lib/src/painting/text_style.dart:396`) and GPUI `font_fallbacks` do. The CSS spelling gives the same string the same meaning on the DOM host. The person approved it on 2026-10-18.
- **Don't:** add a second prop for the fallbacks, or resolve system fonts in Neon. Discovery belongs to void2d's platform layer (`~/metascript/.inbox/void/2026-10-18-system-font-fallback.md`).
- **Pin:** `tests/platform/voidFont.test.ms`
- **Checked:** 2026-10-18, read.

### SF-4 · Solid's `Switch`/`Match` is `<Match fallback>` with `<Case when>` branches

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** `<Switch fallback>` holds `<Match when>` branches and reads them back from `props.children` as an array (`packages/solid/src/client/flow.ts:273-341`; server `packages/solid/src/server/flow.ts:172-266`)
- **RN:** `Switch` is the toggle control (`packages/react-native/Libraries/Components/Switch/Switch.js`)
- **MS:** `matchCall` in `src/macros/ui/element.ms` lowers `<Match>` to one `Match({ cases, fallback })` call; `Match`, `Case`, `CaseKeyed`, `CaseWith`, `CaseKeyedWith` in `src/macros/ui/flow.ms`
- **Why:** React Native's `Switch` keeps its name (SF-1), so Solid's pair moves down one name (the person, 2026-10-16). `children` is one `NeonNode` (PR-1) and cannot be read back as a list, so the element macro collects the branches at compile time, refuses a `<Case>` outside `<Match>` and a `<Match when>`, and the selection keeps Solid's chain: a later `when` is not read once an earlier one wins, and a branch mounts again only when the selected index changes, or with `keyed` when the value does.
- **Don't:** collect the branches at run time; a stray `<Case>` would then fail only when it renders.
- **Pin:** `tests/render/match.test.ms`, `tests/render/matchServer.test.ms`, `tests/browser/match.test.ms`, the `Match`/`Case` programs in `tests/macros/`
- **Checked:** 2026-10-16, read and measured on C, JS, the server build and Chrome.

### SF-5 · `Settings.watchKeys` fires when a watched value's JSON changes, not when a fresh object arrives

- **Verdict:** DIVERGE-INTENTIONAL
- **RN:** `_sendObservations` compares `this._settings[key] !== newValue` on the dictionary every `settingsUpdated` carries (`packages/react-native/Libraries/Settings/Settings.ios.js:58-73`), so a watched object or array value fires on every outside write to any key, changed or not
- **MS:** `Settings.watchKeys` in `src/api/settings.ms` keeps each watched key's JSON text and fires when that text changes
- **Why:** the callback means "this setting changed"; a firing for an equal object is noise RN produces only because its values are fresh JS objects. For strings, numbers and booleans both fire on the same writes (the person, 2026-10-27).
- **Pin:** `tests/api/iosApis.test.ms` "Settings.watchKeys fires per changed watched key for outside writes only, until clearWatch"
- **Checked:** 2026-10-27, read.

### SF-6 · `useWindowDimensions` answers the window its root is mounted in; `Dimensions.get` answers the main window

- **Verdict:** DIVERGE-INTENTIONAL
- **RN:** `useWindowDimensions` is `Dimensions.get('window')` kept in state and refreshed on `Dimensions`' `change` event (`packages/react-native/Libraries/Utilities/useWindowDimensions.js:18-40`), and `Dimensions` holds one process-wide store (`Dimensions.js:33-51`), so every root reads the same window
- **MS:** `mountNativeRoot` (`src/platform/native/host.ms`) gives its root a size signal and sets it with `publishRootWindow`; `useWindowDimensions` (`src/render/environment.ms`) reads that context under an owner and falls back to the process-wide window. `Dimensions` (`src/api/dimensions.ms`) reads `useMainWindowDimensions`, so RN code that asks `Dimensions` keeps its meaning. Breakpoints (`mediaWidth`) follow the root's window. A Raiser guest's root is such a root: its window is the layout box of the node its slot is mounted in (`followBox` in `src/platform/raiser/native.ms`), its `Dimensions` answers the host's main window, and pixel ratio, font scale, color scheme, safe area and keyboard are the host's.
- **Why:** a second native window (a panel beside the board) lays out at its own size, and a component there that sizes itself from the main window is wrong. WORKAROUND.md A2, approved by the person on 2026-10-07: "A2 moves per Host when Neon gets multiple windows".
- **Don't:** read `Dimensions.get('window')` inside a panel to size it; it answers the main window.
- **Pin:** `tests/platform/nativeMultiRoot.test.ms` "each native root's useWindowDimensions answers its own size, and Dimensions.get answers the main window"; `tests/platform/raiserLayoutRefusal.test.ms` "a guest's window is the box its slot is mounted in, at mount and as it changes, and the rest is the host's window"
- **Checked:** 2026-10-29, read, and measured on C with the mock bridge. Color scheme, keyboard and safe area stay process-wide, because the macOS bridge, the only one with several roots, answers them for the whole app (`niColorScheme`, `niKeyboardHeight`, `niSafeAreaInset` in `src/platform/macos/bridge.m`).

### SF-7 · On the web, a selected or checked button is `aria-pressed`, and `togglebutton` is `role="button"`

- **Verdict:** DIVERGE-INTENTIONAL
- **RN:** react-native-web (`~/projects/react-native-web` at `f1b5322`) writes `aria-selected` for selected whatever the role (`packages/react-native-web/src/modules/createDOMProps/index.js:724-727`) and passes a role its table does not know, `togglebutton` among them, to the DOM as written (`modules/AccessibilityUtil/propsToAriaRole.js:10-40`)
- **MS:** `ariaStateValues` in `src/render/web.ms` reads the role (`ariaStateRole`: a role-less `<button>` is a button): on `button` and `togglebutton` the selected or checked state is `aria-pressed`, `false` on a `togglebutton` that is neither; other roles keep `aria-checked` and `aria-selected`. `ariaRole` maps `togglebutton` to `button`. The DOM host rewrites the state when the role changes (`writeAriaRole` in `src/platform/browser/dom.jms`); SSR reads the role first (`src/render/ssr.ms`).
- **Why:** ARIA has no `togglebutton` role and ignores `aria-selected` on a button, so a screen reader never heard that a toggle was on. The native hosts already announce it. Approved by the person on 2026-10-30.
- **Pin:** `tests/render/ssrMarkupServer.test.ms` "SSR writes accessibilityState as the aria attributes the DOM host writes"; `tests/browser/controls.test.ms` "a selected button is pressed, and a later role moves the state to the attribute that role reads"
- **Checked:** 2026-10-30, measured in SSR (C, JS) and in Chrome.

### SF-8 · `onLayout` runs in the frame it measures, after layout and before paint, and its writes are laid out in that frame

- **Verdict:** DIVERGE-INTENTIONAL
- **RN:** Fabric emits layout events and then mounts the same revision (`ReactCommon/react/renderer/mounting/ShadowTree.cpp:370-373`, `emitLayoutEvents` then `mount`); `BaseViewEventEmitter::onLayout` dispatches to JavaScript asynchronously, throttled to the latest frame (`components/view/BaseViewEventEmitter.cpp:37-110`). The screen shows a frame the handler has not seen, and its writes lay out on a later one. Flutter, the anchor of `docs/SCHEDULING.md`, has no onLayout: a size drives a rebuild only through `LayoutBuilder` during layout, and a layout notification that rebuilds "can lead to visual corruption or lags" (`~/projects/flutter` at `f101991`, `packages/flutter/lib/src/widgets/size_changed_layout_notifier.dart:20-25`). The browser runs animation frame callbacks, then loops layout and resize observations before painting, skipping observations no deeper than the last delivered depth to the next frame with "ResizeObserver loop completed with undelivered notifications" (HTML "update the rendering", read 2026-11-09).
- **MS:** every host delivers `onLayout` after layout and before the frame is presented, and lays the handlers' writes out in that frame: Void `layoutPasses` (`src/platform/void/host.ms`) and native `relayout` (`src/platform/native/host.ms`) loop up to 8 passes and then throw "onLayout handlers still change the layout after 8 passes in one frame"; the DOM host (`src/platform/browser/dom.jms`) delivers from one shared ResizeObserver inside the browser's loop, and after a host mutation from the next animation frame, which runs before that frame's layout.
- **Why:** with RN's or Flutter's timing an app that sizes one view from another flashes for a frame, and one that follows an animating size lags a frame for the whole animation. Laying the writes out in the same frame does no more work than the next frame would (the same relayout, one paint fewer); it can only gather that work into one frame. A fixed bound replaces the browser's depth rule because the depth rule defers a child that resizes its parent, a common fit-to-content pattern, to the next frame with an error; the bound settles it and still refuses a handler that never settles.
- **Don't:** deliver after the frame is shown (the DOM host did after a resize it did not make until 2026-11-09: the frame showed the new size with the old handler state); loop without a bound (the native host recursed until the stack overflowed, signal 11).
- **Pin:** `tests/platform/voidInput.test.ms` ("a layout change an onLayout handler makes is laid out in the frame that ran it", "a node an onLayout handler mounts is laid out before the frame is drawn", "an onLayout handler that never settles is refused"); `tests/platform/nativeHost.test.ms` ("a native onLayout handler's write is laid out before the frame it measured ends", "a native onLayout handler that never settles is refused by name"); `tests/browser/dom.test.ms` ("onLayout after a resize the host did not make runs in the frame that laid it out, before the next animation frame", red on the previous DOM host with `next frame|layout 60`).
- **Checked:** 2026-11-09, read (RN, Flutter, HTML) and measured on the native mock host and in Chrome; decided under the person's delegation ("bro chọn").

### SF-9 · On native, `LayoutAnimation` fades or scales only the root of a created or deleted subtree

- **Verdict:** DIVERGE-INTENTIONAL
- **RN:** Fabric's `LayoutAnimationKeyFrameManager` makes a keyframe for every non-move `Insert` and `Remove` mutation that has a configuration (`ReactCommon/react/renderer/animations/LayoutAnimationKeyFrameManager.cpp:435-470`, opacity set to 0 at the start for a view kind), and the differ inserts each node of a new subtree (`ReactCommon/react/renderer/mounting/Differentiator.cpp:1021-1040` inserts the child, then recurses with no old children), so every view in it fades or scales on its own and nested opacities multiply.
- **MS:** `src/platform/native/host.ms` (the `layoutSetFrame` tween branch with `src/motion/layoutAnimation.ms`) animates the inserted subtree root in and the removed subtree root out, keeping removed views until the `delete` phase ends; the browser does the same for inserted elements and drops `delete` (`WORKAROUND.md` N7, parked with native's "next relayout, not next commit" by the person, 2026-11-14).
- **Why:** one fade per subtree shows the subtree at the configured opacity; a child fading inside a fading parent shows the product (0.25 at the halfway point of a linear fade), which no app asked for, and the browser path animates roots too, so the two hosts agree.
- **Don't:** animate every inserted view to match RN's mutation list.
- **Pin:** `tests/platform/nativeLayoutAnimation.test.ms` ("a created view fades in under the easeInEaseOut preset; siblings below slide": "only the inserted root fades, not its children"; "a removed view fades out under the delete phase and is released when it ends").
- **Checked:** 2026-11-14, read (RN `693e9628e8c`); approved by the person ("theo đề xuất đi").

### SF-10 · In the browser, `backgroundColor` is handed to WAAPI as keyframes sampled from Pulse's Oklab mix

- **Verdict:** DIVERGE-INTENTIONAL
- **Motion:** keeps every colour on its JS loop and hands only `opacity`, `clipPath`, `filter` and `transform` to WAAPI, because "WAAPI mixes them in sRGB, but JS animations (and the sampler that estimates a WAAPI value on interrupt) mix them in linear color space, so interrupting one would visibly jump" (`motiondivision/motion` at `6390e6d2`, `packages/motion-dom/src/animation/waapi/utils/accelerated-values.ts:1-13`; `waapi/supports/waapi.ts:48-89`).
- **MS:** `src/motion/waapi.ms` hands `backgroundColor` (engine class `Compositor`) and bakes each connected colour segment into linear-eased keyframes sampled from Pulse's own mix (`offsetKeys`, bisected until the browser's straight line between samples is within 0.5/255 of Pulse); `color` and `borderColor` run on the evaluator as main-thread paint.
- **Why:** Chromium composites `backgroundColor` (`compositor_animations.cc:378-400`): at 1000 elements a handed track costs 4.8 ms/s of main thread against 341 on the evaluator, with no composite failure, and keeps presenting while the main thread is blocked. Sampling removes the jump Motion avoids: the shown colour is within 1/255 of Pulse in Chrome, Firefox and WebKit, where authored sRGB keyframes were 23-31/255 off, and `oklab()` keyframes still were in Firefox (mixed in sRGB) and on translucent pairs in Chrome and WebKit (premultiplied alpha; Pulse mixes alpha straight, as Motion does).
- **Don't:** hand a colour with only its authored keyframes, or as `oklab()` keyframes.
- **Pin:** `tests/browser/motion.test.ms` ("a handed backgroundColor shows Pulse's Oklab mix, so an interrupt at any progress starts from the shown colour"; red on authored keyframes: 184,51,66 shown where Pulse mixes 184,60,73); probe `bench/motion/colors.mjs`.
- **Checked:** 2026-12-02, read (Motion `6390e6d2`) and measured in Chrome 158, Firefox (Playwright 1543) and WebKit 26.6; the person delegated the choice ("chọn option tốt nhất").

### SF-11 · `Haptics.impact`, `notification` and `selection` carry no `Async` and return nothing

- **Verdict:** DIVERGE-INTENTIONAL
- **RN:** none in core; expo-haptics names them `impactAsync`, `notificationAsync`, `selectionAsync` and returns `Promise<void>` (from its public API; its source is not on this disk)
- **MS:** `Haptics` in `src/api/haptics.ms`; the enums keep expo's names
- **Why:** the call is done when it returns, and a promise nobody awaits hides the error of a host without haptics; a plain call throws it where it is made. The person left the choice to Neon (2027-01-01, relayed by alloium-ur). An API whose promise carries a value, such as `launchCameraAsync`, keeps its name.
- **Pin:** `tests/api/deviceApis.test.ms` ("Haptics on a host without them throws where it is called")
- **Checked:** 2027-01-01.

## Props

### PR-1 · `children` is one `NeonNode`; no `children()` helper

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** `children()` resolves the children into a node list a component can inspect (`packages/solid/src/client/core.ts:181`)
- **MS:** `NeonNode` in `src/render/hostTypes.ms`
- **Why:** JSX lowers to one mount function `(host, parent, before)`, so a child list is never materialized and there is nothing to inspect or rewrite (one-NeonNode arc, 2026-09-19).
- **Don't:** bring back `children()`, React's `Children.map` or `cloneElement`; they are the only things that arc gave up, and it gave them up on purpose.
- **Checked:** 2026-10-16, read.

### PR-2 · No `merge` / `omit`: `{...props}` is expanded at compile time by type

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** `merge` and `omit` (`packages/signals/src/store/utils.ts:976`, `:1119`), the 2.0 names of 1.x `mergeProps` / `splitProps`
- **MS:** the spread branch of `src/macros/ui/element.ms`. Fields apply left to right and the later one wins; `null` removes the attribute; `style` in a spread replaces the style; explicit JSX children win over a `children` field; an `Accessor` field stays reactive.
- **Why:** Solid needs `merge` and `omit` because props are getter objects whose getters must survive a copy. Neon's props are plain objects whose reactive fields are `Accessor<T>` values, so a copy keeps them reactive, and the compiler knows every field statically.
- **Pin:** `tests/render/spread.test.ms`, `tests/render/spreadServer.test.ms`
- **Checked:** 2026-10-16, read.

### PR-3 · Destructured props stay reactive; a destructuring default fires on `null`

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** props are getter objects, so destructuring reads each getter once and the binding stops tracking
- **MS:** reactive fields are `Accessor<T>` values, so destructuring copies the accessor. MetaScript has one absent value, `null`, so a default in a destructuring pattern fires on `null` and on a missing field, and not on `""`, `0` or `false` (recompiler `docs/LANG.md`).
- **Why:** destructuring is plain TS; keeping it working is what the TS surface promises (the person, 2026-09-05 and 2026-09-10).
- **Pin:** `tests/render/component.test.ms` "a destructured props parameter reads bare and stays reactive"
- **Checked:** 2026-10-16, read.

### PR-4 · A live value given to a prop that is not an `Accessor` does not build

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** every live prop becomes a getter (`t.objectMethod("get", …)`, `packages/babel-plugin/src/shared/component.ts:320`), so the component follows it whatever type the prop declares
- **MS:** `refuseFrozenProp` in `src/macros/ui/element.ms` refuses it with `[STRICT_READ_UNTRACKED]` and names the prop. The author declares the prop `Accessor<T>`, or writes `untrack(() => …)` where one read is meant.
- **Why:** Neon's props are plain objects (PR-2), so such a prop kept its first value for ever and said nothing. A getter alone would not mend it, because a component reads a plain prop once, and making every prop live costs an effect at each use (the person, 2026-12-30).
- **Pin:** `tests/macros/frozenPropRejected.ms`, `frozenAccessorPropRejected.ms`, `frozenStorePropRejected.ms`; `tests/render/element.test.ms` "an untracked expression given to a function prop is read once, when the props are built"
- **Checked:** 2026-12-31, Solid read at `3b6f839ec`.

## Reactivity

### SR-1 · An accessor is read without a call where its value is asked for

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** a signal is always read by calling it, `count()`
- **MS:** `valueOf` on `Accessor<T>` in `src/core/signal.ms`; the checker applies the `valueOf` protocol where a bare read would not type, so `const [x] = createSignal(2); x * 2` is `4` (`docs/ROADMAP.md` row 3; recompiler `docs/PROTOCOLS.md`)
- **Why:** the compiler sees the type, so it inserts the call Solid has to teach.
- **Pin:** none found by grep under `tests/core/`.
- **Checked:** 2026-10-16, read.

### SR-2 · A boundary always receives an `Error`

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** `ErrorAccessor = Accessor<unknown>` (`packages/solid/src/client/flow.ts:19`)
- **MS:** a thrown string arrives as an `Error` carrying it; throwing any other non-`Error` value is a compile error (recompiler `1debbcc8`)
- **Why:** the boundary sees the same object on C and on `--target=js`, and a fallback does not have to narrow `unknown`.
- **Pin:** `tests/render/errorBoundary.test.ms`
- **Checked:** 2026-10-16, read.

### SR-3 · `onCleanup` without an owner throws

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** `onCleanup` with no owner emits the dev-only `NO_OWNER_CLEANUP` warning and returns; production is a silent no-op (`packages/signals/src/signals.ts:90-100`; `core/owner.ts:305-311` `cleanup` returns when there is no context; `documentation/solid-2.0/08-dev-diagnostics.md:949`)
- **MS:** `onCleanup` in `src/core/cleanup.ms` throws "onCleanup called outside a reactive context will never be run" in every build. Host code that may run without an owner checks `getOwner()` before it registers, because there the work has no lifetime to end (`keep` in `src/platform/browser/dom.jms`, as Solid's `addEventListener` registers nothing, `packages/web/src/client.ts:950-980`).
- **Why:** a cleanup that never runs is a resource leak no build reports; Neon fails loud at the call (the person, 2026-10-16: keep the throw unless the call is not really an error).
- **Pin:** `tests/core/owner.test.ms` (the two "outside a reactive context" cells), `tests/browser/dom.test.ms` "listeners added with no owner attach and are released by the host"
- **Checked:** 2026-10-16, read.

### SR-4 · A plain value read directly in a component body throws in a debug build

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** a component body runs under `untrack(fn, "<Name>")` (`packages/solid/src/client/core.ts:241-290`). A read there of a pending async value throws `[PENDING_ASYNC_UNTRACKED_READ]` (`packages/signals/src/core/dev.ts:857-872`), and a read of any other reactive value only warns `[STRICT_READ_UNTRACKED]` (`core.ts:1809`, `dev.ts:874-896`). Both are dev-only.
- **MS:** `assertTrackedRead` in `src/core/runtime.ms` throws both, inside `when (debug)`; `untrack(fn, label)` in `src/core/signal.ms` sets the label and `createComponent` (`src/render/component.ms`) runs the body under "a component body". A release build carries neither check.
- **Why:** a read that never updates is a bug the page shows only later, so a debug build fails at the read (the person, 2026-10-16, on SR-3's rule: keep the throw unless the call is not really an error; and on these checks: "nếu nó hữu ích thì giữ trong debug, xóa ở prod"). A one-time read is written `untrack(() => …)`.
- **Pin:** `tests/core/strictRead.test.ms` (debug and `--release`, C and JS)
- **Checked:** 2026-10-17, read; measured on C and JS.

## Render

### RD-1 · A ref array is composed at compile time, and only a literal one

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** `applyRef` flattens an array at run time (`packages/universal/src/universal.ts:563-564`)
- **MS:** `composeRefs` (`src/render/bind.ms`), emitted by `src/macros/ui/element.ms`. Nested arrays and `null` entries flatten away; an empty array is an error; an array held in a variable is a type error.
- **Why:** the compiler sees the literal, so a component receives one function.
- **Pin:** `tests/render/ref.test.ms`
- **Checked:** 2026-10-16, read.

### RD-2 · A ref's apply phase runs under the mounting owner

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** `runWithOwner(null, () => applyRef(resolved, element))` (`packages/universal/src/universal.ts:569`)
- **MS:** `setupRef` and `applyRef` in `src/render/bind.ms`
- **Why:** the in-tree `StatusBar` and `WebView` refs register work under that owner, so it is cleaned up with the component.
- **Pin:** `tests/render/ref.test.ms`
- **Checked:** 2026-10-16, read.

### RD-3 · `<Void ref>` receives a `VoidAreaHandle`, not a node

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** a ref receives the element
- **MS:** `src/render/voidAreaHandle.ms`; `docs/VISION.md`
- **Why:** a Void area is a GPU scene, not a host node; the handle is what an author can act on.
- **Checked:** 2026-10-16, read.

### RD-4 · Hydration finds served nodes by position, not by `_hk` keys

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** `getNextElement` and `gatherHydratable` (`packages/web/src/client.ts`)
- **MS:** `src/render/claim.ms`, the `claim` capability of `Host`
- **Why:** `docs/RENDER-MODEL.md` "Hydration". A Neon mount creates nodes in document order, so position finds every node a key would, without an attribute on every template root.
- **Pin:** `tests/render/hydrate.test.ms`, `tests/browser/hydrate.test.ms`
- **Checked:** 2026-10-16, read.

### RD-5 · A boundary parks its content in a holder it owns, and `Host.release` frees it

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** the boundary's tree is a computed that holds the content as a heap value (`packages/signals/src/boundaries.ts:544`, `:550`); the output pass swaps between that value and the fallback (`:625`, `:657`) and the garbage collector frees what nothing holds.
- **MS:** `errorRows` and `loadingRows` in `src/macros/ui/flow.ms` mount the content once in a `Row` whose `keep` is a holder node the boundary creates and never attaches; `removeRow` moves a kept row's span into it and `Host.release(holder)` frees what is parked when the boundary is disposed, after the content's owner (`src/render/reconcile.ms`, `src/render/hostTypes.ms`).
- **Why:** C has no GC, so host nodes that nothing shows still need an owner and a free. The holder is that owner, and the content keeps its nodes and state through a fallback as it does in Solid. A tree that never finished mounting is freed, as Solid recomputes a tree that failed.
- **Pin:** `tests/render/erroredKeep.test.ms`, `tests/render/loading.test.ms`, `tests/render/keepRows.test.ms`, `tests/platform/voidPark.test.ms`
- **Checked:** 2026-10-16, read and measured on mock and void hosts.

### RD-6 · A region resolves its parent through its anchor

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** the top level is a value with no parent: `render` inserts it into the container it was given (`packages/universal/src/universal.ts:591`) and `insert` closes over a fixed `parent` (`:134`).
- **MS:** `regionParent` in `src/render/claim.ms` asks `Host.parentOf(anchor)` at every update after the first, and `regionNode` (`src/render/node.ms`) and `listRegion` (`src/render/listRegion.ms`) reconcile into the answer.
- **Why:** a `NeonNode` pushes its nodes into a parent (PR-1), so a region that sits at the top of a parked row has the holder, not the page, as its parent when it next updates. The anchor is the one node that always sits where the rows go.
- **Pin:** `tests/render/keepRows.test.ms`
- **Checked:** 2026-10-16, read and measured on the mock host.

### RD-7 · A server async value travels as a typed JSON string, not as seroval

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** the server serializes each async value with seroval into the `_$HY.r` global, keyed by owner id (`packages/web/serialization/src/serializer.ts:144, 182-209`), and the client evaluates the JS that seroval wrote.
- **MS:** `renderToStream` (`src/render/ssr.ms`) writes `<script>(self._$HY||(self._$HY={r:{},e:{},m:{}})).r["<id>"]="<json>"</script>`, where `<json>` is `JSON.stringify<T>` derived from the memo's `T` at compile time and escaped by `scriptLiteral` (`src/render/hydrationRecords.ms`). A rejected memo writes its sanitized message into `.e["<id>"]`. The client decodes with `JSON.parse<T>` (`src/render/hydrateMemo.ms`), and a decode failure names the id and the decoder's error.
- **Why:** seroval walks a value by reflection, which C does not have. A typed JSON codec gives the same bytes on C and JS. A `T` that JSON cannot encode is refused at compile time, not when the page is served. Rejections get their own `.e` map because the JSON codec refuses a generic value-or-error wrapper.
- **Pin:** `tests/render/renderToStreamServer.test.ms` (record bytes and escaping), `tests/browser/hydrateAsync.test.ms` (hydrate reads the record, zero requests)
- **Checked:** 2026-10-16, read and measured on C, JS and Chrome.

### RD-8 · The tracking run of an adopted value is a real run on C

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** a hydrating compute that adopts a serialized value runs once to record its dependencies, with the global `fetch` and `Promise` swapped for fakes that never settle, and its result is discarded (`packages/solid/src/client/hydration.ts:491-525` `subFetch`; RFC `documentation/solid-2.0/05-async-data.md` "The tracking run").
- **MS:** `traceRun` (`src/render/traceRun.ms`) swaps `fetch` and `Promise` on JS, as Solid does. On C it runs the compute and discards the result.
- **Why:** C has no global `fetch` to swap. Solid's run already leaks a request after a non-fake `await` (the RFC's documented limit), and on C every adopted compute behaves like that case. What the page shows is the same on both backends; only the discarded request differs.
- **Pin:** `tests/render/hydrateAsync.test.ms` (zero requests on JS, one discarded run on C)
- **Checked:** 2026-10-16, measured on C and JS.

### RD-9 · A 3D pointer event reaches the nearest hit, not every intersection

- **Verdict:** FOLLOWS-RN
- **R3F:** `intersect` lists every object the ray hits, nearest first, with each hit's handler-bearing ancestors as entries of their own (`packages/fiber/src/core/events.ts:205-277`), and `handleIntersects` calls the handler of every entry until `stopPropagation` (`:281-393`); `stopPropagation` also stops delivery to farther objects (`:355-375`). The docs state it: "The `intersections` array in the event includes all objects intersecting the ray, not just the nearest" (`docs/API/events.mdx:61-64`).
- **RN:** one topmost target, found by walking children from the top of the z-order: Android `findTouchTargetView` (`packages/react-native/ReactAndroid/src/main/java/com/facebook/react/uimanager/TouchTargetHelper.kt:219`), iOS `hitTest:withEvent:` over `reverseObjectEnumerator` (`packages/react-native/React/Views/RCTView.m:200`). Babylon's `scene.pick` agrees: it keeps the closest hit (`~/projects/_babylon/Babylon.js` `449e8a7`, `packages/dev/core/src/Culling/ray.core.ts:851`).
- **MS:** the 2D half is built: the Void host presses only the topmost pressable under the pointer and bubbles through its ancestors until `stopPropagation` (`src/render/event.ms` `stopPropagation`, `src/platform/void/host.ms`), and gives what no 2D handler takes to the area's layers, top paint order first, through `AreaLayer.hit` (`src/render/voidAreaHandle.ms`). The 3D half follows the same rule on that hook (`src/components/scene3d/pointer.ms`): Void's `rayFromScreen` and `pickNearestOn` find the nearest hit, `pointerdown` walks its 3D ancestors until `stopPropagation`, only the innermost node with a press handler presses, the pressed node captures the pointer until release, and `Scene3D onPressMissed` hears a still click that hits nothing. A scene with no pointer handler never picks.
- **Why:** one target per press is what a View inside the same area already gets, so 2D and 3D handlers see one rule; what lies behind the nearest hit is occluded on screen, and an author who wants it asks Void for the ray's hits.
- **Don't:** deliver to farther objects and expect `stopPropagation` to undo it, as R3F does; a handler behind the hit would then run before the nearer one can stop it.
- **Pin:** 2D: `tests/platform/voidPointer.test.ms` ("a pressable drawn over another takes the press alone", "stopPropagation stops a pointer event at the node that calls it", "a layer hears what no 2D handler takes, top layer first"), `tests/render/scene2dEvents.test.ms`. 3D: `tests/render/scene3dPointer.test.ms` (nesting cases mirror `scene2dEvents.test.ms` "a gesture around a plain press"), `tests/device/scene3dPointer.ms` (mesh, HUD View on top, miss, through the real window host).
- **Checked:** 2026-10-22, read; decided under the person's delegation for the void-endgame arc (decision D2).

### RD-10 · `<Node id>` attaches a node it does not own

- **Verdict:** FOLLOWS-R3F
- **R3F:** `<primitive object>` places an existing object and never disposes it: "Primitives will not dispose of the object they carry on unmount" (`docs/API/objects.mdx:166`); `removeChild` skips dispose for `type === 'primitive'` (`packages/fiber/src/core/reconciler.tsx:347`, `:417`).
- **MS:** `Node` in `src/components/scene3d/node.ms`, exported beside `useScene3D()` and `useSceneNode()`: it places an existing `NodeId3D` under the current scene parent, binds `NodeProps` onto it and refuses a changed `id`. On unmount it frees only what Neon mounted under it and gives the node back under its former parent before its former next sibling; when that parent is gone it parks the node in a hidden, detached group of the scene, because Void exports no detach (`.inbox/void/2026-10-22-export-detach-for-3d-nodes.md`). It never calls `remove`.
- **Why:** a node made outside Neon belongs to whoever made it; disposing it on unmount would free what the caller still holds. This is R3F's rule, not a departure from it; the entry exists because every other Scene3D component owns and removes its node (`src/components/scene3d/core.ms` `ownNode`).
- **Don't:** expect an unmounted `<Node>` to free its node; the caller closes it.
- **Pin:** `tests/render/scene3dHost.test.ms` ("Node places an app-made node, mounts its children under it, and gives it back without freeing it")
- **Checked:** 2026-10-22, read; decided under the person's delegation for the void-endgame arc (decision D5).

### RD-11 · Scene3D's default tone curve is Linear without `hdr`, Filmic with it

- **Verdict:** DIVERGE-INTENTIONAL
- **R3F:** `gl.toneMapping` is `ACESFilmicToneMapping` unless the Canvas is `flat` (`packages/fiber/src/core/configuration.ts:308`), with or without an HDR target.
- **MS:** `Scene3D` in `src/components/scene3d/scene.ms` leaves Void's default `ToneMode.Linear` (`void/src/void3d/renderer.ms` `Renderer`, after Heaps `h3d.scene.pbr.Renderer`) on an LDR scene and sets `ToneMode.Filmic`, Void's ACES fit (`void/src/void3d/toneMap.ms` `filmic`), when `hdr` is on. `toneMapping` overrides either default; LDR scene programs apply the chosen curve too (`void/src/void3d/shader3d.ms` `toneMapped`).
- **Why:** an LDR scene holds colours in [0,1], and Linear shows them as authored at exposure 1; the ACES fit maps 1.0 to about 0.80, so every authored white would dim. With `hdr` the scene holds values above 1 that need a curve, and there Neon takes R3F's ACES default.
- **Don't:** expect R3F's look from an LDR Scene3D without setting `toneMapping={ToneMode.Filmic}`.
- **Pin:** `tests/render/scene3dLook.test.ms` ("an LDR Scene3D keeps Void's linear curve at exposure 1 and reserves no tone map", "hdr reserves the tone map at mount, defaults to the ACES curve and refuses a change")
- **Checked:** 2026-10-22, read; decided under the person's delegation for the void-endgame arc (decision D8).

### RD-12 · A page that differs from the tree throws in a debug build and is rebuilt in a release build

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** dom-expressions throws `Hydration Mismatch` in development only; in production `getNextElement` creates the one node whose `_hk` key it did not find and hydration goes on (`~/projects/dom-expressions` at `27a88be`, `packages/dom-expressions/src/client.js:277-283`).
- **React:** the cursor is positional, as Neon's; a mismatch throws `HydrationMismatchException` and queues an error saying "this tree will be regenerated on the client" (`packages/react-reconciler/src/ReactFiberHydrationContext.js:388-415`), reported through `onRecoverableError` (default `reportGlobalError`, `ReactFiberErrorLogger.js:123`). Svelte does the same for a whole root: `hydrate` catches, clears the target and mounts (`~/projects/svelte` at `6eb720a`, `packages/svelte/src/internal/client/render.js:131-146`).
- **MS:** `refuse` in `src/render/claim.ms` throws the message in a debug build. In a release build it records the first message on the claim and turns every later host op into a plain create or insert; `hydrate` (`src/render/hydrate.ms`) then disposes that tree, removes the container's children, mounts the tree again with `render` while the claim still serves the page's records, and logs the message with `console.error`. A page that matches pays one `null` check.
- **Why:** a claim finds a node by position, not by key, so after the first difference nothing says which served node belongs to which later tree node; only the whole root can be rebuilt, as React rebuilds. The claim never throws in a release build, because a throw from inside a region happens during a flush and halts reactivity, which a release build never revives.
- **Pin:** `tests/render/hydrateRefusal.test.ms` (debug and `--release`, C and JS: a missing node at the top level and in a region, extra children in an element, in a region's element and in the container, a record kept through the rebuild)
- **Checked:** 2026-10-24, read; measured on C and JS.

### RD-13 · `getRequestEvent` reads only the render's owner, and the event is `{ request: { url, headers } }`

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** `getRequestEvent` reads the AsyncLocalStorage store that `provideRequestEvent` fills, and only when that store is empty falls back to the caller's render context found through its owner (`~/projects/solid-next` at `84dada77`, `packages/web/src/server.ts:6448-6470`, `renderContextOf` :6662). The event is `{ request: Request; locals }` (`client.ts:120`), `undefined` outside a request.
- **MS:** `serve` (`src/render/serve.ms`) sets the event on the served render's root owner with `setContext`; `getRequestEvent()` reads it through the owner and is `null` outside a request and on the client. `RequestEvent { request: { url, headers } }`, `headers.get(name)` by any case of the name.
- **Why:** C has no AsyncLocalStorage, so the owner path is the only one both targets have; one record type works on both targets, and C has no Fetch `Request`.
- **Don't:** keep a module-global current request: two requests in one workerd isolate would read each other's.
- **Pin:** `tests/render/serveServer.test.ms`
- **Checked:** 2026-10-24, measured on C and JS; decided under the person's delegation ("tự trả lời").

### RD-14 · Disposing a hydrate that still waits for a lazy module cancels it

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** `hydrate` defers the root's render behind `loadModuleAssets` and returns `() => disposer && disposer()`. `disposer` is assigned only when the preload settles, so a dispose before then does nothing and the tree mounts later anyway, fresh when the preload failed (`~/projects/solid-next` at `84dada77`, `packages/web/src/client.ts:2428-2484`). A Loading boundary waiting for its own assets does check: a disposed owner drops its resume (`packages/solid/src/client/hydration.ts:2147`). Vue hydrates an async component after its load only `!instance.isUnmounted` (`~/projects/vue-core` at `bf5f0dd`, `packages/runtime-core/src/apiAsyncComponent.ts:156`).
- **MS:** the `Dispose` that `hydrate` (`src/render/hydrate.ms`) returns while the page's modules load marks the wait cancelled: when they load nothing is claimed, and when one fails the failure is logged and nothing is rendered. A dispose after the claim disposes the mounted tree. The module still loads and stays registered, so a later mount does not fetch it again.
- **Why:** a caller that disposes has given the container up, usually to another mount (hot reload, a test, a host that unmounts and mounts again). Measured with Solid's timeline in Neon, C and JS: the late claim meets the new mount's nodes; a debug build throws "hydrate: the page has no <p>" from a promise and halts reactivity for the whole app, and a release build removes the new mount's nodes and mounts a second live tree that no handle disposes. Cancelling is the rule Solid already applies to its boundaries, taken to the root.
- **Don't:** dispose a pending hydrate and expect the page to come alive later; call `hydrate` again for that.
- **Pin:** `tests/render/lazyHydrate.test.ms` ("a hydrate disposed before its lazy module loads never claims the page", "… leaves a later mount into the same container alone", "… fails to load renders nothing"), C and JS, debug and `--release`; on C each goes red when the dispose does nothing before the load.
- **Checked:** 2026-10-25, read and measured on C and JS; approved by the person ("nếu vẫn muốn làm thì ghi vào REFERENCE").

### RD-15 · `<Detailed>` picks its level by projected screen size, not camera distance

- **Verdict:** DIVERGE-INTENTIONAL
- **R3F:** drei `Detailed` takes `distances` and one child per level (`~/projects/drei` at `bf6f4ad`, `src/core/Detailed.tsx:9`, `:19`) and calls three's `LOD.update(camera)` each frame (`:21`), which picks by world distance divided by `camera.zoom` (`~/projects/three.js` at `9b4a2ac`, `src/objects/LOD.js:250-259`).
- **MS:** `Detailed` in `src/components/scene3d/detailed.ms` takes `radius`, descending `thresholds` and an optional `cullingRatio`/`forcedLevel`, and shows the child Void's `MeshLod.select` names from the projected size (`void/src/void3d/meshLod.ms`, after Heaps' mesh LOD). Neon gathers radius, world scale, camera and projection; the selection math is Void's.
- **Why:** the name and the one-child-per-level shape are drei's, so an R3F author finds the component; the criterion is Void's, because Void's renderer already selects mesh LOD by projected size and a second, distance-based rule in Neon would pick differently from Void for the same scene and field of view. A projected-size threshold also stays right when the field of view or the viewport changes, which a distance does not.
- **Don't:** pass drei's `distances`; the prop does not exist and the checker refuses it.
- **Pin:** `tests/render/scene3dDetailed.test.ms` ("Detailed selects its level by Void MeshLod projected size, like Heaps Mesh LOD", "Detailed world scale grows the projected size and forcedLevel overrides the selection")
- **Checked:** 2026-11-01, read; the person approved the name and the criterion on 2026-11-01.

### RD-16 · Scene3D has `<Label3D>`, a drawn text label, and no `<Text3D>`

- **Verdict:** DIVERGE-INTENTIONAL
- **R3F:** drei `Text3D` extrudes a typeface into a `TextGeometry` mesh (`~/projects/drei` at `bf6f4ad`, `src/core/Text3D.tsx:5`, `:32`).
- **MS:** `Label3D` in `src/components/scene3d/label3d.ms` draws a void2d label onto a quad through Void's `WorldLabel` (`void/src/void3d/worldLabel.ms`), redraws it only when text, size or style change, and turns it to the active camera when `billboard`. Void has no extruded text geometry, so nothing in Scene3D answers drei's `Text3D`.
- **Why:** giving the label drei's name would promise extruded geometry it does not have, and `Text3D` reads next to React Native's `Text` as the same component in 3D. A label is what the component is.
- **Don't:** expect depth, bevels or a typeface file; the label is flat and uses the Void area's font.
- **Pin:** `tests/render/scene3dLabel.test.ms` (refusals), `tests/device/label3d.ms`, `tests/device/label3dFont.ms`
- **Checked:** 2026-11-01, read; the person approved the name on 2026-11-01.

### RD-17 · `<RenderTexture>` renders Neon views into a texture, not a 3D scene

- **Verdict:** DIVERGE-INTENTIONAL
- **R3F:** drei `RenderTexture` renders its children, a separate 3D scene with its own camera, into an FBO through `createPortal` (`~/projects/drei` at `bf6f4ad`, `src/core/RenderTexture.tsx:51`, `:83`).
- **MS:** `RenderTexture` in `src/components/scene3d/renderTexture.ms` lays out and draws its children, ordinary Neon views, as a void2d scene into a target texture of `width` × `height`, and hands the texture and its material to `ref` for a `Mesh` to show.
- **Why:** the case Neon needs is a 2D interface on a 3D surface (a screen, a panel, a sign), which Neon's own views already describe; a second 3D scene inside a texture has no consumer yet. The name stays drei's because the role is the same: children become a texture a mesh shows.
- **Don't:** put Scene3D components inside it and expect a nested 3D render.
- **Pin:** `tests/render/scene3dRenderTexture.test.ms` (refusals), `tests/device/renderTexture.ms`, `tests/device/renderTextureChildren.ms`
- **Checked:** 2026-11-01, read; the person approved keeping it on 2026-11-01.

### RD-18 · In one `style`, a field that loads again does not hold the fields beside it

- **Verdict:** DIVERGE-INTENTIONAL
- **Solid:** the live bindings of an element are merged into one effect (`~/projects/solid-next` at `3b6f839ec`, `packages/babel-plugin/src/dom/template.ts:193` `wrapDynamics`), and a compute that throws `NotReadyError` ends there, pending, with nothing applied (`packages/signals/src/core/core.ts:517`), so a field that loads holds every one beside it.
- **MS:** `bindStyleFields` (`src/render/bind.ms`) is one effect as well, and catches `NotReadyError` at each field: the field that loads again keeps what it last wrote, and the others are written at once. At the first mount the boundary above still waits for every field.
- **Why:** in `style={{ width: a(), opacity: b() }}` the author sees two values, and nothing in the code ties `opacity` to what `a()` loads.
- **Don't:** read two fields that must change together from two sources; derive both from the one that loads.
- **Pin:** `tests/render/styleFields.test.ms` ("a field that loads again keeps its value and the ones beside it move at once, for a signal of the module and of a prop")
- **Checked:** 2027-01-01, Solid read, Neon measured on C and JS; decided by the person ("mọi thứ đã clear để làm", 2027-01-01).
