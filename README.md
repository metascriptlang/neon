# Neon

**An AI-native UI framework: the TypeScript and JSX that coding models already write, compiled to
native code, with app UI and GPU graphics in one tree, on every platform.**

[![UnderRealm: a card duel drawn by Neon's Scene3D on Void](docs/media/underrealm.gif)](https://underrealm.io/)

[UnderRealm](https://underrealm.io/), a card game written in Neon: one full-window `<Void>` in an
[Ion](https://github.com/metascriptlang/ion) window, the table, cards, particles, torches and turn
banners written as `Scene3D` components and drawn by
[Void](https://github.com/metascriptlang/void), at 120 fps on a Retina MacBook.

> Neon is in active development and not released. Everything this page calls working runs today;
> what is designed but not built is marked **not yet**.

## Contents

- [Why Neon](#why-neon)
  - [1. AI native](#1-ai-native)
  - [2. Native all the way down](#2-native-all-the-way-down)
  - [3. One tree for app UI and graphics](#3-one-tree-for-app-ui-and-graphics)
- [How it works](#how-it-works)
- [The agent loop](#the-agent-loop)
- [What you get](#what-you-get)
- [What works today, and what does not yet](#what-works-today-and-what-does-not-yet)
- [Commands](#commands)

---

## Why Neon

Everything in Neon follows from three priorities.

### 1. AI native

A coding agent should be able to write a real app, run it, see it, operate it and verify it,
on every platform, without a person in the loop. Neon takes its own route there:

- **No new language to learn.** A language invented for agents is one no model has in its
  weights. Neon's surface is TypeScript, JSX, function components, React Native's components and
  events (`View`, `Text`, `Pressable`, `onPress`, `StyleSheet`) and Solid's signals, the
  vocabulary models have read millions of times. An agent writes Neon from what it already
  knows.
- **A compiler that teaches back.** Where TypeScript would let a mistake through to a blank
  screen, MetaScript's checker and Neon's macros refuse it at compile time, naming the mistake
  and the form to write: `a .map row that takes an index is written <For each={xs}>`,
  `<Badge> has no prop 'lable'`. 76 rejection programs pin those messages
  (`tests/macros/run.sh`).
- **The running app is an instrument.** A development build (`msc run --hcr`) serves its own UI
  tree, its kept state and its drawn frames, takes presses, drags, typing and scrolls through the
  same input path a person's touch takes, and lets the agent hold the clock and advance it instead
  of sleeping. [The agent loop](#the-agent-loop) shows each step.

### 2. Native all the way down

Neon is written in [MetaScript](https://metascriptlang.org), which compiles to C. Outside the
browser there is no JavaScript at all, not for the UI and not for the app's own logic: an iOS,
Android or desktop app is one native binary. `View` and `Text` become `UIView`,
`android.view.View` and AppKit views; where a platform has no widget set worth mapping,
[Void](https://github.com/metascriptlang/void) draws them on the GPU. In the browser the same
source compiles to plain JavaScript on the DOM, with no React runtime.

### 3. One tree for app UI and graphics

A `<Void>` is one more element, laid out like a `View`. Inside it,
[Void](https://github.com/metascriptlang/void), a native GPU layer written in MetaScript, draws
every pixel, and its 2D and 3D vocabularies are JSX components, as React Three Fiber is to
Three.js. Signals, context and owners cross the boundary unchanged, so a game is an app whose only
child is one full-window `<Void>`, and a 3D view in a settings screen is one more child.

```tsx
<Void style={{ flex: 1 }}>
	<Scene3D>
		<Camera3D position={vec3(0.0, 3.0, 7.0)} pitch={0.35} />
		<DirectionalLight rotation={eulerQuat(1.0, 2.6, 0.0)} castShadow={true} />
		<Mesh geometry={cube} rotation={eulerQuat(0.0, angle(), 0.0)} castShadow={true} />
		<Show when={showModel()}>
			<Gltf data={model} position={vec3(1.5, 0.0, 0.0)} />
		</Show>
	</Scene3D>
	<View style={{ position: "absolute", top: 8, left: 8 }}>
		<Text>HP: {hp()}</Text>
	</View>
</Void>
```

(trimmed from `examples/scene3d.ms`; `msc run examples/scene3d.ms` opens it in a desktop window.)

---

## How it works

```tsx
export function Counter(): NeonNode {
	const [count, setCount] = createSignal(0);
	return <View style={styles.container}>
		<Text style={styles.value}>{count().toString()}</Text>
		<Pressable onPress={() => setCount(count() + 1)}>+</Pressable>
	</View>;
}
```

(`examples/components/counter.ms`; the same component runs in `examples/ios/app.ms` and
`examples/android/app.ms`.)

1. **JSX compiles to mount code, not to a runtime tree.** A compile-time macro
   (`src/macros/ui/element.ms`) lowers each JSX site to the code that mounts it. A `NeonNode` is a
   function `(host, parent, before) => void`; rendering a node is calling it
   ([docs/RENDER-MODEL.md](docs/RENDER-MODEL.md)).
2. **Reactivity is decided by type.** Solid 2.0's model (`src/core/`): signals, memos, split
   effects, owners, stores. A signal is an `Accessor<T>`, every value prop is one, and a change
   updates the one spot that reads it, with no re-render and no diff. Where Neon departs from
   Solid or React, and why: [docs/REFERENCE.md](docs/REFERENCE.md).
3. **One `Host` contract under every platform** (`src/render/hostTypes.ms`). Neon owns reconcile;
   the platform, or [Void](https://github.com/metascriptlang/void), owns paint and GPU
   ([docs/RENDER-LAYERS.md](docs/RENDER-LAYERS.md)).
4. **Pieces that compose.** [Ion](https://github.com/metascriptlang/ion) owns the window, input
   and native chrome; Neon the app tree; [Void](https://github.com/metascriptlang/void) the pixels
   of a GPU area, a WebGPU-shaped layer with one backend per platform API; Yoga the layout; Pulse
   the motion ([docs/VISION.md](docs/VISION.md) "Three pieces").
5. **One source, two backends.** C for desktop, mobile and terminal; JavaScript for the browser.
   Platform code sits in `when (macos) { … }` / `when (js) { … }` blocks, and a branch not taken
   is never type-checked.

---

## The agent loop

A Neon app in development is something an agent operates, not something it guesses about. The
agent writes TypeScript and JSX, builds, and then sees, operates and holds time in the running
app until the result is verified, through one set of tools the app serves itself.

- **One set of tools on every host.** The same tools are meant to drive iOS, Android, macOS,
  Windows, Linux and the browser. Today they run on Void windows and the native host.
- **Time moves when the agent moves it.** With the clock held, the agent advances it and then
  reads, so a screenshot or a state read never races an animation, a timer or a transition.
- **Input takes the person's path.** Taps, typing, drags and scrolls go through the host's own
  input path, so what they prove holds for a person's finger, and an operation that cannot land
  is refused by name.
- **Edits land in the running app.** `msc run --hcr` reloads each edit on every target and keeps
  component state; the agent hears what was kept, rebuilt and remounted.
- **Mistakes are named at compile time.** The checker and the macros refuse a wrong line with the
  form to write, and a failed build reports its diagnostics as data.
- **One command verifies.** Build, run the tests and judge every screen in one structured report
  (WIP).

### The tools

| tool | what the agent gets | status |
|---|---|---|
| `getTree()` | the UI tree: tag, text, value, focus, whether it presses, frame in logical pixels; a node's id is its child path (`0.1.2`) | done: socket `tree`, `scopeTree` |
| `captureFrame()` | the next drawn frame, numbered, with its pixels readable | done for Void areas: `scopeCapture` |
| `press(target)` | a press on a node by id or by its text | done: socket `press`, `scopePress` |
| `typeText(text)` | text into the focused field | done on Void windows: socket `type`, `scopeType`; native host WIP |
| `drag(points)` | a finger held across calls, its moves carrying their own times, so a drag or a fling runs on the held clock | done: `scopeDown`, `scopeMove`, `scopeUp`, `scopeCancel` |
| `scroll(dx, dy)` | a ScrollView moved through the area's own wheel path | done: `scopeScroll` |
| `elementFromPoint(x, y)` | the node under a point, delivering nothing | done: `scopeHitAt` |
| `getState()` | each mounted component and the values a reload keeps for it | done: socket `components` |
| `version()` | whether anything changed since the last read | done: `scopeVersion` |
| `clock.hold()`, `clock.advance(ms)`, `clock.release()` | time held and advanced by the agent: timers, `performance.now()` and frames move only when it moves them, and it can ask what is still animating or decoding | done in debug builds on the C backend: `holdNativeClock`, `advanceNativeClock`, `releaseNativeClock`, `motionSettle`, `imagesLoading` |
| `subscribe(listener)` | reloads, refreshes and build results as JSON Lines | done: socket `subscribe`, `NEON_EVENTS`, `msc run --hcr --events` |
| `measure(target)` | a node's computed box, padding, margins and measured text | WIP |
| `readConsole(cursor)` | the app's console output, paged by a cursor | WIP |
| `evaluate(code)` | code run inside the running app | WIP |
| `emulate(options)` | color scheme, font scale, window width, locale and reduced motion, set on the running app | WIP |
| `profile()` | frame pacing and where each frame's time goes | WIP |
| `record(options)` | motion recorded on the held clock, as a contact sheet or an animation | WIP |
| `matchScreenshot(reference)` | a screen compared with a reference picture, node by node | WIP |
| `getAccessibilityTree()` | the accessibility tree, with unnamed or unreachable controls flagged | WIP |
| `test(name, steps)` | scripted steps (press, type, advance the clock, expect) that run unchanged on every host | WIP |
| `verify()` | one command: build, run the tests, and judge each screen in light and dark, at several widths and at the largest text size | WIP |

**Socket** is the control channel: JSON-RPC 2.0 over a local socket, one message per line, the
shape MCP speaks, open to any agent. The `scope…` and clock tools are an in-process API
(`src/devtools/scope.ms`, `src/animation/nativeClock.ms`) that Alloium's MCP server serves to an
agent today; moving them onto the socket is WIP. Protocol, limits and measurements:
[docs/DEVTOOLS.md](docs/DEVTOOLS.md); each concept with its mechanism:
[docs/AGENT-NATIVE.md](docs/AGENT-NATIVE.md). Written for agents building an app, not working on
Neon: a start-here page, `AGENTS.md` and stable diagnostic IDs are WIP.

```text
$ NEON_CONTROL=7777 NEON_EVENTS=events.jsonl msc run --hcr app.ms

→ {"jsonrpc":"2.0","id":1,"method":"ping"}
← {"jsonrpc":"2.0","id":1,"result":{"protocol":1,"host":"Ion window"}}
→ {"jsonrpc":"2.0","id":2,"method":"press","params":{"target":"text:tap"}}
← {"jsonrpc":"2.0","id":2,"result":{"x":…,"y":…}}
→ {"jsonrpc":"2.0","id":3,"method":"components"}
← {"jsonrpc":"2.0","id":3,"result":[{"component":"Counter","module":…,"state":{"count":"6"}}]}
```

---

## What you get

The result of the three priorities, per platform.

### Where it runs

| host | `View` / `Text` become | state |
|---|---|---|
| iOS | `UIView` / `UILabel` | runs on a physical iPhone; device lane `tests/ios/` ([docs/IOS.md](docs/IOS.md)) |
| Android | `android.view.View` / `TextView` | runs on a physical phone, signed APK and AAB ([docs/ANDROID.md](docs/ANDROID.md)) |
| macOS | AppKit views on an [Ion](https://github.com/metascriptlang/ion) window | [docs/MACOS.md](docs/MACOS.md) |
| Windows | Neon's own views on DirectComposition | primitives only; other components abort by name ([docs/WINDOWS.md](docs/WINDOWS.md)) |
| Linux | void2d, in a full-window `<Void>` on an [Ion](https://github.com/metascriptlang/ion) window | runs, drawn by [Void](https://github.com/metascriptlang/void) into Ion's X11 content window; native GTK4 widgets are decided, not written, and wait on Ion's GTK4 port |
| Browser | DOM, with SSR, hydration and an edge lane in workerd | `tests/browser/` in real Chrome, `tests/edge/` |
| [Void](https://github.com/metascriptlang/void) | void2d / void3d on Metal, D3D12, Vulkan, GL / GLES3, WebGPU, WebGL2 | full-window on an [Ion](https://github.com/metascriptlang/ion) window or Void's own app window, browser canvas included; embedded `<Void>` beside native views on iOS only |
| Terminal | ANSI boxes, keyboard and mouse | `runTerminal`, `tests/terminal/` |
| Raiser | the app runs in a VM, the host stays native | Alloium's editor and phone preview ([docs/RAISER.md](docs/RAISER.md)) |

Which component each host renders, and the props a host accepts and ignores:
[docs/PLATFORMS.md](docs/PLATFORMS.md).

### In the box

- **Components** (`src/components/`): React Native's core set (View, Text, Image, TextInput,
  Pressable and the Touchables, ScrollView, FlatList / SectionList / VirtualizedList, Modal,
  Switch, WebView, Video, CameraView, …), SVG, and opt-in device APIs in `src/api/` (Linking,
  Clipboard, AsyncStorage, Notifications, Geolocation, …).
- **Graphics in `<Void>`:** `Scene2D` (sprites, tile groups, vector `Graphics` with gradients and
  patterns, masks, animated frames) and `Scene3D` (meshes, lights with shadows, cameras and
  `OrbitControls`, glTF with skinned clips and morphs, particles, decals, lines, 3D labels, LOD,
  render textures, HDR, bloom and tone mapping, `useFrame` on a per-area clock). Shader effects
  are material and renderer props; writing a shader is
  [Void](https://github.com/metascriptlang/void)'s shader DSL, below the JSX binding. Coverage of
  Void's modules, row by row: [docs/voidComponents.md](docs/voidComponents.md).
- **Style and theme:** `createStyles` checked at compile time, variants, themes
  ([docs/STYLE.md](docs/STYLE.md)).
- **Motion and navigation:** Pulse's `AnimatedValue`, `spring` and `timing`, `LayoutAnimation` and
  `Presence` (`src/motion/`); stack, native-stack, tab and drawer navigators with linking
  (`src/navigation/`, [docs/navigationModel.md](docs/navigationModel.md)).
- **Controls composed from primitives** (Slider, Picker, DateTimePicker): `neon-ui/`, written once
  for every host.

### Compared with React Native

| | React Native | Neon |
|---|---|---|
| language | JSX and TypeScript | JSX and TypeScript |
| on iOS, Android and desktop | your JS, in a JS engine, calling native through JSI | the same source compiled to C; no JS engine |
| in the browser | React and react-native-web on the DOM | the same source compiled to plain JavaScript on the DOM; no React runtime |
| agent workflow | external tools per platform | tree, state, input, frame capture and a held clock served by the app itself |
| GPU, 3D, games | separate libraries (Skia, three.js over expo-gl), each its own root | `<Void>` in the same tree; signals, context and owners cross it |
| platforms | iOS and Android in core; Windows, macOS and web as separate projects; no Linux | iOS, Android, macOS, Windows, Linux, browser and terminal hosts in this repo |
| updates | re-render a component and diff its output | a signal updates the one spot that reads it; JSX compiles to mount code, no runtime tree |

**Honest trade-offs:** React Native has versioned releases, a large community and npm's plugin
registry. Neon has none of that yet: it builds from a checkout, React Native libraries do not run
on it, Windows renders the primitives only, and Linux draws through
[Void](https://github.com/metascriptlang/void) until its GTK4 host is written.

---

## What works today, and what does not yet

- **Working:** the reactive core, the JSX macro and both emission tiers; native hosts on iOS,
  Android, macOS and Windows; the DOM host with SSR and hydration;
  [Void](https://github.com/metascriptlang/void) areas with `Scene2D` and `Scene3D` in macOS,
  Windows and Linux windows, the browser canvas and inside an iOS app; the terminal host; hot
  reload on every target; the control channel, dev scopes and held clock.
- **Not yet:** the tools marked WIP above; Android and desktop `<Void>` beside native views; more
  than one `<Void>` per [Ion](https://github.com/metascriptlang/ion) window; Linux native widgets;
  the components Windows still aborts on.
- **Where the order lives:** [docs/ROADMAP.md](docs/ROADMAP.md). Open framework bugs and the
  gate's known reds on `main`: [BUGS.md](BUGS.md). What the compiler cannot express yet is a card
  for the compiler, never a workaround here.

---

## Commands

```bash
msc run examples/counter.ms                  # signals and an effect, no UI
msc run examples/scene3d.ms                  # a desktop window: 3D scene, glTF model, HUD
msc test tests/core/signal.test.ms           # one test file, native; add --target=js for the JS lane
bash tests/run.sh                            # the full gate: macros, apps, native, JS, Chrome, edge
```

`deps/yoga` is a symlink into the sibling `../yoga`;
[Void](https://github.com/metascriptlang/void), [Ion](https://github.com/metascriptlang/ion) and
Pulse are imported from their sibling checkouts. Contributing, the contracts that need a yes
before they change, and the git model: [CLAUDE.md](CLAUDE.md).

## License

MIT
