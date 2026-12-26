# Neon — vision

**One interface for every kind of rendering.** A developer writes Neon: JSX, function components,
lifecycle hooks, props, fine-grained reactive state. From that one interface they build application
UI, a game, a shader view, a 3D scene, or any mix of them, for iOS, Android, macOS, Windows, Linux
and the browser, with or without WebGPU. The developer never sees a boundary between these kinds of
rendering. The boundaries exist inside Neon, and Neon keeps them out of the developer's code.

`RENDER-LAYERS.md` says who paints on each platform, `RENDER-MODEL.md` how JSX becomes mount code,
and `ROADMAP.md` what is built next. This file holds the goal that those three documents serve.

## One interface, no runtime tree

The JSX macro emits the mount code for each site: the most efficient render function, which behaves
as if a tree existed, without keeping a VNode tree at runtime: a `NeonNode` is a function, and rendering a node is calling it
(`RENDER-MODEL.md` "The one concept").
Components, hooks, props and reactivity work the same way on every host, because the macro targets
the `Host` contract (`src/render/hostTypes.ms`) and never a platform.

## Worlds, nested one way

```
Application UI world         native host (iOS, Android, desktop) or DOM host (browser)
  View = UIView / android.view.View / <div>      Text = UILabel / TextView / <span>
  ├─ <Void>                  a tag like View, laid out like View
  │    Void world            one GPU surface; Void draws every pixel in it, as Flutter does on its canvas
  │    View = void2d rect                         Text = void2d text
  │    + 3D in Void's own terms: Scene3D, Mesh, Material, Texture, Camera3D, …
  └─ <WebView>               a tag like View, laid out like View
       Web world             an embedded browser engine (WebView2, WKWebView) with its own JS runtime;
                             it talks to the app over IPC, as Tauri does
```

- **A component is written once.** A component built from `Text` and `View` runs on iOS, Android, the
  web and Void. **Where it is mounted** decides whether it becomes native views or void2d. The
  component neither knows nor chooses.
- **Nesting goes one way: Application UI → Void, never Void → Application UI.** A Void area holds
  only Void components. A game's HUD is written with `Text` and `View`, but inside the Void area
  they are void2d. No native view and no DOM element ever lives inside a GPU surface.
- **An embedded browser is one more element of the Application UI world.** `<WebView>` sits beside
  `View` and `<Void>`, and layout places it. Like a native view, it never lives inside a Void area.
  On the desktop this is Ion's webview laid out as an element: the host parents `webviewNode` where
  its tree puts it and tells Ion the bounds (`ionWebviewSetBounds` in `ion/src/platform/bridge.h`).
- **The desktop Application UI world is a native host too, the React Native model.** It runs on an
  Ion window behind the same `src/platform/native/bridge.h` as iOS and Android, and the webview is
  one of its elements, not the root. macOS maps `View` and `Text` to AppKit views and Linux to GTK4
  widgets. Windows has no widget layer worth mapping, so, as React Native for Windows does, its
  components are Neon's own views on the OS compositor: RNW's Fabric component views ported onto
  DirectComposition (`WINDOWS.md`, decided 2026-10-14).
- **A game is an app whose only child is one `<Void>` filling the window.** It uses the same
  interface as an app, with no separate mode for games.
- **An application UI can live entirely in Void,** the way Flutter does, and that is also an
  app-level choice. It buys the same pixels everywhere. It costs native look and feel, and it
  depends on everything in "What a Void area owes the app" below, accessibility first.

## Across the boundary

The developer sees one tree. Inside, a `<Void>` is a separate root on the void host
(`RENDER-LAYERS.md` "Void as a native component"). These rules are what keep that
separate root invisible.

- **One owner tree across the boundary.** The inner root is created under the owner of the
  `<Void>` element. Signals, memos, context and theme read inside a Void area track and update
  exactly as they do outside it. The outer owner's cleanup disposes the inner root and releases
  its surface. React Three Fiber shows what happens otherwise: React context does not cross a
  reconciler root there, and every provider has to be bridged by hand. Neon has one reactive
  runtime, so it has no reason to repeat that.
- **One change, one displayed frame.** A signal that updates a native label and a void2d text
  shows both changes in the same displayed frame. Otherwise the two worlds visibly drift apart,
  the tell of a boundary. That takes one commit that spans the platform compositor's transaction
  and Void's present (on iOS, `CAMetalLayer.presentsWithTransaction`).
- **What "written once" guarantees.** The same component in two worlds gets the same **layout**,
  because Yoga computes both. It gets the same **style** for every property both worlds support,
  and a property one world lacks is an error at the declaration, not a silent drop. It does
  **not** get the same pixels: outside Void, the platform draws. Text can **wrap differently**,
  because the OS measures text outside Void and Void's own shaper measures it inside. Only a
  shared font file narrows that gap.

**A `<WebView>` is not a transparent root, and the doc does not pretend it is.** A Void area runs
in the same process, the same runtime and the same owner tree, so the rules above can hold. A
webview runs another engine with its own JS runtime: no signal, context or owner reaches into it.
Everything crosses as a message over IPC, as in Tauri. Neon's DOM host running inside a webview is
a second Neon app joined to the first by IPC, not one shared tree. This boundary cannot be removed,
so Neon makes it explicit: the `<WebView>` element carries the channel, and nothing pretends the
content inside belongs to the outer tree.

## What a Void area owes the app

A Void area draws every pixel itself, so it must also provide what the platform gives a native view
for free. Without these, face 2 below cannot carry a real app's UI.

- **Accessibility.** A GPU surface has no accessibility tree, so text and controls drawn in Void
  are invisible to a screen reader. Void keeps a semantics tree beside its node tree and mirrors
  it to the platform's accessibility API, as Flutter does.
- **Text input.** `TextInput` with committed and composing text runs inside a Void area on the
  void host, which places the IME candidate window at the caret (`setImeRect`).
  Selection and clipboard are still missing.
- **Focus.** Focus inside one Void area exists; keyboard focus and tab order running through the
  boundary in both directions, from native views into a Void area and back out, do not.
- **A fallback chain.** The chain is WebGPU → WebGL2 → no GPU. What a Void area shows with no GPU
  at all, and what it renders server-side (`src/render/ssr.ms`), have to be decided, not left to
  fail silently.

## The hosts under the umbrella

| world | host | `View` / `Text` become |
|---|---|---|
| Application UI, iOS / Android | native, React Native's model | `UIView`, `android.view.View` / `UILabel`, `TextView` |
| Application UI, desktop | native on an Ion window, React Native's model | AppKit views (macOS), GTK4 widgets (Linux), Neon's own views on DirectComposition (Windows, `WINDOWS.md`) |
| Application UI, browser | DOM, react-native-web's model | `<div>` / `<span>` |
| Void, on every platform, browser included | void host (`src/platform/void/host.ms`) | void2d rect / void2d text |
| Terminal | terminal host (`src/platform/terminal/host.ms`) | ANSI lines; it speaks its own tags (`<box>`, `<text>`) today |

Which of these exist is recorded in `PORT-STATUS.md` and `ROADMAP.md`, not here.

## Void's two faces

1. **An advanced rendering area.** `<Void>` is one tag of the Application UI world. Inside it, Void's
   own tags draw 2D, 3D, shaders and games through a WebGPU-shaped interface. The backend is native
   on each platform: Metal, D3D11, GL/GLES3, WebGPU, WebGL2. The browser treats a Void area as one
   more native component, a canvas, so the same Void code runs there. That it runs as fast as on
   iOS or Android is a goal, not a measurement.

   **In the browser, Void is JavaScript that calls WebGPU directly**: MetaScript compiled with
   `--target=js`, not wasm. Neon's DOM host and Void then share one JS runtime, so signals, context
   and owners reach inside a `<Void>` exactly as they reach any other child, and no call crosses a
   JS↔wasm boundary. This path is not built yet. Today's web build is wasm: sokol and the bridge
   compiled by emscripten (`void/src/host/gpu.wms`, `--os=emcc`), shipped as a WebGPU artifact and a
   WebGL2 artifact (`void/README.md`). Getting to JS needs:
   - a GPU layer for the JS target, written in MetaScript over WebGPU, because sokol is C;
   - JS versions of the C pieces under the text stack (fontstash, stb_truetype, the shaper void2d P3
     brings);
   - an answer for the WebGL2 floor: a JS path over WebGL2 too, or WebGPU only on the JS target;
   - size budgets (`void/docs/VOID2D.md` guardrail 6) measured in JS bytes instead of wasm bytes;
   - a measurement of what the CPU side (walk, layout, shaping) costs in JS against wasm.
2. **A host for Neon's vocabulary.** Void understands `Text` and `View` and maps them to void2d. So
   a UI written for the browser or for React-Native-style mobile also runs inside Void, drawn with
   WebGPU into a canvas or a Metal view instead of with HTML or native components.

The mechanics of face 1, meaning what exists on Void's side and what is missing on Neon's, are in
`RENDER-LAYERS.md` "Void as a native component".

## Inside a Void area

Scope expanded with the person on 2026-10-07: Neon must expose all existing Void
render concepts through JSX, like React Three Fiber over Three.js, not stop at the
initial five 3D components. The baseline inventory, candidate mappings and required
acceptance are in [voidComponents.md](voidComponents.md). GPU commands/passes and
new backends remain outside that goal; the original owner/binder model remains.

Decided with the person on 2026-10-03. The frame integration is built: each `Scene3D` and
`Scene2D` registers an `AreaLayer` with its area, and the window host prepares and draws the
layers in the content's paint order (`RENDER-LAYERS.md`; pins `tests/render/scene3dArea.test.ms`,
`tests/platform/voidLayerOrder.test.ms`). `useFrame`, the per-area clock, `<Void fallback>` and
layer error routing are in `voidComponents.md` X-01/X-03. The components are in
`src/components/scene3d/`, re-exported by `src/components/scene3d.ms`. The original 16-case
contract runs again: `msc test --no-color tests/render/scene3d.test.ms` on tree
`5cc571a3639f94f6505e64989c97fb86964b21c5`, installed binary `108218c7b`, Void `3edff8a`,
exit 0, 16 own / 334 total cases (2026-10-22). The dated paragraphs below record how it was
blocked before; none of them describes the current state.
`msc run out/scene3dReachable.ms` on `e80c2002`, using `mockHost` and Void's pre-uploaded-resource
fixture, observed `nodes=3 group.x=7`, HUD `HP: 42`, a camera resolved at 640×480, terminal
scene/context closure and all four UI parent errors. The throwaway smoke was removed afterwards;
this proves the reachable Scene3D/Group/pre-uploaded Mesh/Camera3D path, not Light's enum JSX,
GPU uploads or pixels.

The branch's full `bash tests/run.sh` on the same toolchain exited 1: native 50/54 files passed
(the three carried Void-host reds plus the new compiler-blocked Scene3D file), JS 48/49
executed files passed with five native-only skips (the carried Yoga enum-re-export failure),
and Chrome 3/3 files passed. This is not a land verdict: the complete Scene3D contract still
cannot run.

Later consumer measurement, 2026-10-05, shared machine, source/test tree
`59293670f8f076782081b87f63ab3789a1abc1ae`, installed binary/support `8ea0b65d7`:
`msc test tests/render/scene3d.test.ms` exits 1 with 468 type errors in the element macro
(`NodeKind` identity and enum-literal conversion); no one of its 16 cases reaches runtime.
`msc run out/scene3dConsumer.ms` also exits 1 at the original
`<Light kind={LightKind.Point}>`, with `Undefined variable 'LightKind_Point'`.
The collision and both enum roundtrip reductions still fail on C and JS; all eight
renamed/no-enum/direct-enum/numeric control runs pass on that build. No alias, ordinal
cast or hand-built JSX replaced the original expressions. These are the same two parked
compiler families, not a new measured Neon runtime failure. Their current fix/deployment
state belongs to the compiler cards linked by `BUGS.md`; this run gives no newer full-gate
or pixel verdict.

Consumer remeasurement, 2026-10-06, source/test tree
`2de0549b95cee13d4e6d197f41776b248172ed10`, installed binary/support `f31716cad`:
`msc test tests/render/scene3d.test.ms` exits 1 with 470 type errors; all 16 cases
remain before runtime. The same `NodeKind` macro failures remain, with two additional
errors at Void `src/void3d/scene.ms` `findByName`: its const `stack` cannot be popped
or pushed. `msc run out/scene3dConsumer.ms` exits 1 with three errors: unchanged
`LightKind_Point` plus those two Void errors. The latter are part of the existing
Void inbox note `2026-10-05-const-value-arrays-become-read-only.md`, not a Neon fix.
Neither original path reaches runtime; no full gate or pixel claim follows.

Consumer remeasurement, 2026-10-07, source/test tree
`121385f4499b6371b4916ea757d303f1794e8ace`, installed binary/support `8506eaf03`,
Void pulled fast-forward from `6870116` to `b278254`:
`msc test tests/render/scene3d.test.ms` exits 1 with 471 type errors;
`msc run out/scene3dConsumer.ms` exits 1 with three errors. The original
NodeKind macro failures, `LightKind_Point` and Void `findByName` const stack
writes remain. All 16 cases and the original Light JSX remain unchanged.
The contract also rejects `createSignal<CameraProjection>` with the function-layout
diagnostic and its old `Program` comparison against Void's new `ProgramKey`.
The standalone `msc run out/scene3dProjectionSignal.ms` isolates the signal
failure without JSX and exits 1 with one type error; it is recorded in the existing
union-signal compiler card. The ProgramKey assertion still needs Neon migration.
Void's `docs/NEON.md` now records target drawing, checked target textures and pick UV
as implemented; those APIs do not resolve these compiler/const-array blockers.
No runtime, full-gate or pixel proof was obtained.

The default-material assertion was then migrated to compare the complete
`ProgramKey.of(Program.Lit)`, retaining all 16 cases and original JSX. Measured
source/test tree `7834e15e86325e58c7ee833967e5c4634e96e4f8`, same installed BUILD
and Void: `msc test tests/render/scene3d.test.ms` exits 1 with 470 errors (-1).
Read-only candidate `/Users/le/metascript/.wt/wt-name-to-symbol/msc-n2s-r8`, owner
arc tip `9ef213864` on main `83897c728`, reports only three errors for the same
contract: CameraProjection signal function layout and two Void const-stack writes.
Its `run out/scene3dConsumer.ms` reports only the two Void const-stack errors.
The macro diagnostics disappear on this candidate, but it is not installed;
these are build-time findings, not runtime acceptance or a land/sync authorization.

Later pinned remeasurement on installed `0d83c4867` / Void `d255ffb`, Neon `89c9012`:
the original contract has 468 errors (-2 const-stack errors), Light one (-2).
Matching r8 (binary `356b1a0fd75d`, source/support `f65616348`) now runs the original
Light consumer: nodes=4, group.x=7, light.power=3, camera=640x480; disposal closes
scene/context and leaves zero nodes. Its full 16-case contract still stops before
runtime on one CameraProjection union-signal layout error. Raw 2D core is now
written and its twelve-case JSX contract runs on that candidate; installed has nine
known enum-macro errors. See `voidComponents.md` for coverage and proof limits.
No full gate/frame/pixel acceptance follows; no source land or deployment is claimed.

A Void area speaks two vocabularies, and the author always knows which one they are in: 3D is
written in 3D's own terms, Application UI starts at a `View`, and the one place the two meet is
a texture.

```tsx
<Void style={{ flex: 1 }}>
  <Scene3D>
    <Camera3D active position={[0, 3, 8]} />
    <Mesh geometry={quad} position={[0, 2, 0]} rotation={[0, 0.4, 0]}>
      <Material>
        <Texture width={600} height={400}>
          <View style={{ flex: 1, padding: 24 }}>
            <Text>Shop</Text>
            <Pressable onPress={buy}><Text>Buy</Text></Pressable>
          </View>
        </Texture>
      </Material>
    </Mesh>
  </Scene3D>
  <View style={{ position: "absolute", top: 8, left: 8 }}>
    <Text>HP: {hp()}</Text>
  </View>
</Void>
```

- **`View` and `Text` are void2d, nothing more.** Where one is placed decides what it is. Directly
  in `<Void>` it is HUD: 2D drawn onto the screen, laid out by yoga over the area and moved by no
  camera, which is what the void host does today. Inside a `<Texture>` it is 2D drawn into that
  texture. Inside a `View`, everything is Application UI, as on every other host.
- **3D is written in 3D's terms.** `Scene3D`, `Group`, `Mesh`, `Material`, `Texture`, `Light`,
  `Camera3D` are the names of Void's own types, so a reader of Neon code and a reader of Void code
  call one thing by one name. Objects are placed by transform (`position`, `rotation`, `scale`). A
  camera sits in the tree like any object, so a camera that follows a character is a camera nested
  under it.
- **2D enters 3D as a texture on a mesh, as in every engine read for this.** UI in a 3D world is
  not a special panel: it is a `View` drawn into a `Texture` that a `Material` samples on a `Mesh`.
  The author sees the real cost: UI that looks soft up close needs a larger texture, not a
  different `View`. A press on the mesh reaches the `Pressable` inside: the pick ray hits the mesh,
  the hit's UV becomes a pixel of the texture, and that pixel goes through the HUD's hit test.
- **Yoga lays out boxes; transforms place objects.** Every 2D root, the HUD and each texture's
  `View`, is its own yoga root, sized by the area or by the texture. Nothing in a `Scene3D` takes
  part in flexbox.
- **`Scene2D` is the 2D counterpart of `Scene3D`:** void2d under its own camera (pan, zoom,
  rotation) instead of fixed to the screen, drawn at its place among its siblings: one placed
  after a `View` draws over it, as in React Native. Its children are placed by
  coordinates, not by flow.
- **Each tag has a fixed set of parents.** `View`, `Text`, `Pressable` and `TextInput` live in
  `<Void>`, a `Texture`, a `Scene2D` or another void2d node. `Group`, `Mesh`, `Light` and
  `Camera3D` live in a `Scene3D` or under another 3D node; a `Material` lives in a `Mesh` and a
  `Texture` in a `Material`. A misplaced tag is an error: at compile time when its parent is in the
  same JSX expression, at mount when a component boundary hides the parent. One `NeonNode` type
  serves every host (`src/render/hostTypes.ms` `NeonNode`), so a component's result does not say
  which world it belongs to. A `NeonNode` typed by world would move every case to compile time; it
  changes that contract and is a decision of its own.

The alternatives rejected on the way, each with the source that ruled it out, what Neon builds
first on what Void already has, and what Void still has to add are in `void/docs/NEON.md`.

## Many Void areas in one app

An app may hold several independent `<Void>` tags. That is an anti-pattern, but it must work.

- **Shared once per process:** the GPU device (`MTLDevice`, D3D11 device, EGL context, `GPUDevice`),
  pipelines and shaders, the glyph atlas, textures. This is the expensive part.
- **Owned by each `<Void>`:** its drawable or swapchain, its size and DPI, its frame policy. This is
  the cheap part: a `CAMetalLayer` is one layer with a pool of about three buffers, and one
  `GPUDevice` can configure several canvases.
- **Rejected: render every area into one large offscreen target and copy a slice into each area.**
  Each area is still its own native view and still needs its own surface to display into, so the
  surfaces are not saved and every area pays one extra copy per frame. The one-pass benefit comes
  just as well from the shared device, with one pass per area in one command buffer.
- **An optimisation for one backend, not the model: one window-sized surface under the Application
  UI, with each `<Void>` a viewport of it.** It is worth it only where the number of contexts is
  the real limit, as on WebGL2, where each canvas is its own context and cannot share resources.
  The trap is that when native UI scrolls or animates, the OS compositor moves native views in that
  frame, while the Void viewport follows only in Void's next frame. The area then trails its
  frame by one visible step. A surface per tag has no such lag, because the compositor moves it
  with its parent.

## Three pieces: Ion → Neon → Void

A game engine owns window, events, sound and rendering in one piece. MetaScript splits that into
three pieces that compose: **Ion** owns the window and everything around it, **Neon** owns the app's
tree and what it shows, **Void** owns the pixels of a GPU area. One row per concern; the pointer is
where it is written down.

| concern | owner | written down in |
|---|---|---|
| window, lifecycle, multiple windows | Ion | `ion/src/windowManager.ms`; capability matrix in `ion/TODO.md` |
| events and input: capture, routing into a region, focus, IME | Ion delivers, Neon dispatches to its nodes | `ion/src/input.ms`, `ion/docs/WINDOW-CONTENT.md`; `src/platform/void/host.ms` `clickAt`, `src/platform/native/host.ms` |
| frame clock, one vsync source per window | Ion | `ion/docs/WINDOW-CONTENT.md` "Frame clock"; "Window, frame and input" below |
| a GPU region in the window | Neon parents a visual on Ion's root, Void draws | `ion/docs/WINDOW-CONTENT.md`, `src/platform/ion/window.ms`, `void/docs/EMBED.md` |
| native content root, the region a native UI tree lives in | Ion gives the root and device, Neon builds on them | `WINDOWS.md` "What Ion gives" |
| webview | Ion; Neon lays it out as an element | `ionWebviewNode`, `ionWebviewSetBounds` in `ion/src/platform/bridge.h`; "Worlds, nested one way" above |
| native chrome: tray, menu bar, dialogs, notifications, hotkeys, keychain, updates | Ion | `ion/TODO.md` capability matrix |
| generator, build, packaging | Ion | `ion/docs/PROJECT-GENERATOR.md`; `PROJECT-GENERATOR.md` here keeps what Neon still asks of it |
| UI tree, reactivity, reconcile, layout | Neon | `RENDER-MODEL.md`, `RENDER-LAYERS.md` Layer A |
| Application UI host: `View` and `Text` as platform views | Neon | `src/platform/native/host.ms`, `IOS.md`, `ANDROID.md`, `WINDOWS.md` |
| pixels inside a `<Void>`, 2D and 3D | Void | `RENDER-LAYERS.md` Layers B and C, `void/docs/EMBED.md` |
| audio on the desktop | Ion owns the device, Neon the API (decided 2026-10-15) | Ion opens and runs the device (`ion/src/audio.ms`); Neon keeps expo-av's `Audio` as the one API and decides what plays, mixes and stops (`src/platform/ion/audio.ms`); Void stays out |
| a game's sounds, on every target | Ion gives the W3C Web Audio API, Neon the layer a game writes (2026-12-24) | `ion/src/webAudio.ms`; `src/api/sound.ms`, shaped as Babylon's AudioV2 (`audioEngineV2.ts` @dafb8b0): `createSound` for a short sound that plays over itself, `createAudioBus` for a volume that reaches what plays. expo-av's `Audio` stays for one file with a position and a status, and for recording |

## Window, frame and input: Ion and Neon

Whether an app is application UI, a game, or both at once, each part runs at its most native cost,
or its laziest.

- **One vsync source per window, owned by Ion.** Each window declares its frame policy.
  Application UI redraws on demand, when something changed. A Void area is on demand or continuous.
  An idle app draws nothing.
- **A Void area's frame never passes through reconcile.** It has its own clock. The host drives Void
  (`viewFrame` on one view per area, `void/docs/EMBED.md`), and Void owns no loop and no window.
  A game keeps control of simulation step, present timing and pacing.
- **What a game needs is exposed through Neon, not around it:** raw and relative pointer input,
  pointer lock, borderless full screen, vsync mode. Input reaches a Void area without a per-event
  allocation at high polling rates.
  Today `<Void ref={handle => …}>` hands the app a `VoidAreaHandle`
  (`src/render/voidAreaHandle.ms`): pixel size, scale, `onResize`, `requestFrame`, raw `onKey`
  (scancode, mods, consumed mods, unshifted, text, action), `onText`, `onPreedit` (the cursor in
  UTF-16 units of the text, the unit of every MetaScript string index, as Ion reports it), `onPointer` (button, motion, wheel, leave, in window
  pixels as Ion reports them), `onFocus` and `setImeRect`. Subscriptions end with the `<Void>`'s
  owner, handle subscribers see each event before Neon routes it to the area's focused node (a touch raw: its
  down at once, a frame's moves as one, its lift, a cancel as a leave, `device` naming touch or mouse), and an
  Ion window host reaches the area's `Scene2D` through `areaScene(handle)`
  (`src/platform/ion/window.ms`, `examples/voidDraw.ms`). Vsync mode is not in it, and the allocation
  per event is not measured. Pointer lock is an element's, a `<View>`'s as much as a `<Void>`'s, because a
  number field dragged past the edge of the screen needs it as a camera does; full screen is the window's
  (`setWindowFullscreen`), borderless because a swapchain made for composition has no exclusive mode.
- **Ion holds no element tree.** A window is an empty root; a Void visual, a webview and native views
  are all nodes the app parents in it, positions and hit-tests itself, forwarding a pointer event to
  a webview with `ionWebviewForwardPointer`. Ion's frame clock is per window: `FrameOnDemand` or
  `FrameContinuous`, drawn on `onFrame` (`ion/docs/WINDOW-CONTENT.md`). An app that is one
  full-window `<Void>` runs today on Windows: `runWindow` in `src/platform/ion/window.ms`, measured
  in `ROADMAP.md` "Recently done" and `BUGS.md`. A Void area beside other elements waits on a host
  that places and hit-tests more than one visual.
- **Audio never goes through the tree.** It runs on the device's own thread; Neon only carries
  control.

## Open

- **A native sibling drawn over a Void area**, for example a UIKit button floating over a game.
  Either it is allowed, and the OS compositor stacks the views, or a Void area is always opaque
  and nothing overlaps it.
- **One Yoga tree or two.** Either the Void world runs its own layout from the size the Application
  UI gives the `<Void>` tag, or one Yoga tree runs through the boundary.
- **One animation model for both worlds.** Native animation runs on the platform compositor's
  thread, while Void animates on its own clock. The Animation API in `ROADMAP.md` has to drive
  both, with the same timing curve.
- **Shared resources.** An image or font used in both worlds is decoded and loaded twice today.
  Text that has to match needs the same font file on both sides.
- **Threads.** UIKit runs on the main thread, and Void may render on its own thread. A reactive
  update then crosses a thread boundary, and the one-frame rule above has to hold across it.
