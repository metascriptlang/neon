# Neon

Write UI the way AI writes it best; ship it as native code everywhere.

Neon's surface is the one coding models know best: TypeScript, JSX, function components and
React Native's components and events (`View`, `Text`, `Pressable`, `onPress`, `StyleSheet`),
on Solid's fine-grained signals. Underneath it, outside the browser, there is no JavaScript at
all: Neon is written in [MetaScript](https://metascriptlang.org), which compiles to C, so an app
runs as native code on native views, and a `<Void>` element opens a GPU area in the same tree for
2D, 3D, shaders and games. One codebase reaches iOS, Android, macOS, Windows, Linux, the browser
and the terminal. The goal and its rules are in [docs/VISION.md](docs/VISION.md).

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

Graphics live in the same tree. A `<Void>` is one more element, laid out like a `View`;
inside it, Void draws every pixel on the GPU, and its 2D and 3D vocabularies are JSX
components, as React Three Fiber is to Three.js:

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

(trimmed from `examples/scene3d.ms`; run `msc run examples/scene3d.ms` from this checkout.)
Signals, context and the owner tree cross the `<Void>` boundary unchanged, and a game is an
app whose only child is one full-window `<Void>`.

[![UnderRealm: a card duel drawn by Neon's Scene3D on Void](docs/media/underrealm.gif)](https://underrealm.io/)

[UnderRealm](https://underrealm.io/), a card game built this way: one full-window `<Void>` in an Ion window on macOS, the
table, cards, particles, torches and turn banners written as Neon `Scene3D` components and drawn
by Void.

## Built for AI-driven development

- **The interface a model already writes.** An agent writes Neon from what it knows of React,
  React Native and TypeScript; there is no new DSL. The few places Neon departs from Solid or
  React are listed with their reasons in [docs/REFERENCE.md](docs/REFERENCE.md).
- **Mistakes stop by name, not as a blank screen.** The compiler type-checks props and every
  `createStyles` entry against `Style`; a prop name no host knows aborts naming it. An agent reads
  the message and fixes the line.
- **The running app is an API.** With `--hcr`, an edit reloads into the running app on every
  target, keeping its state. An agent reads the UI tree and the kept state, presses, drags,
  types and scrolls through the same input path a person's touch takes, captures the drawn frame,
  and holds the clock, advancing it instead of sleeping, so a read never races an animation.
  Concept by concept against Expo's Exact, with what is still missing:
  [docs/AGENT-NATIVE.md](docs/AGENT-NATIVE.md).

## Compared with React Native

| | React Native | Neon |
|---|---|---|
| on iOS, Android and desktop | your JS, in a JS engine, calling native through JSI | the same source compiled to C; no JS engine |
| in the browser | React and react-native-web on the DOM | the same source compiled to plain JavaScript on the DOM; no React runtime |
| GPU, 3D, games | separate libraries (Skia, three.js over expo-gl), each its own root | `<Void>` in the same tree; signals, context and owners cross it |
| platforms | iOS and Android in core; Windows, macOS and web as separate projects; no Linux | iOS, Android, macOS, Windows, Linux, browser and terminal hosts in this repo |
| updates | re-render a component and diff its output | a signal updates the one spot that reads it; JSX compiles to mount code, no runtime tree |

## How it works

- **No runtime tree.** A compile-time macro (`src/macros/ui/element.ms`) lowers each JSX site
  to its own mount code. A `NeonNode` is a function `(host, parent, before) => void`; rendering
  a node is calling it ([docs/RENDER-MODEL.md](docs/RENDER-MODEL.md)).
- **Reactivity by type.** Solid 2.0's model (`src/core/`): signals, memos, split effects, owners,
  stores. A signal is an `Accessor<T>`, every value prop is one, and the checker reads it through
  `valueOf`, so `count * 2` works without a call. Where Neon departs from Solid or React, and
  why: [docs/REFERENCE.md](docs/REFERENCE.md).
- **One `Host` contract** (`src/render/hostTypes.ms`) under every platform. Neon owns reconcile;
  the platform, or Void, owns paint and GPU ([docs/RENDER-LAYERS.md](docs/RENDER-LAYERS.md)).
- **Three pieces compose:** Ion owns the window, input and native chrome, Neon the app tree,
  Void the pixels of a GPU area, Yoga the layout, Pulse the motion. Void is native GPU rendering
  written in [MetaScript](https://metascriptlang.org), a WebGPU-shaped layer with one backend per
  platform API
  ([docs/VISION.md](docs/VISION.md) "Three pieces").
- **One codebase, two backends:** C for desktop, mobile and terminal; JavaScript for the browser.
  Platform code sits in `when (macos) { … }` / `when (js) { … }` blocks.

## Where it runs

| host | `View` / `Text` become | state |
|---|---|---|
| iOS | `UIView` / `UILabel` | runs on a physical iPhone; device lane `tests/ios/` ([docs/IOS.md](docs/IOS.md)) |
| Android | `android.view.View` / `TextView` | runs on a physical phone, signed APK and AAB ([docs/ANDROID.md](docs/ANDROID.md)) |
| macOS | AppKit views on an Ion window | [docs/MACOS.md](docs/MACOS.md) |
| Windows | Neon's own views on DirectComposition | primitives only; other components abort by name ([docs/WINDOWS.md](docs/WINDOWS.md)) |
| Linux | void2d, in a full-window `<Void>` on an Ion window | runs, drawn by Void into Ion's X11 content window; native GTK4 widgets are decided, not written, and wait on Ion's GTK4 port |
| Browser | DOM, with SSR, hydration and an edge lane in workerd | `tests/browser/` in real Chrome, `tests/edge/` |
| Void | void2d / void3d on Metal, D3D12, Vulkan, GL / GLES3, WebGPU, WebGL2 | full-window on an Ion window or Void's own app window, browser canvas included; embedded `<Void>` beside native views on iOS only |
| Terminal | ANSI boxes, keyboard and mouse | `runTerminal`, `tests/terminal/` |
| Raiser | the app runs in a VM, the host stays native | Alloium's editor and phone preview ([docs/RAISER.md](docs/RAISER.md)) |

Which component each host renders, and the props a host accepts and ignores:
[docs/PLATFORMS.md](docs/PLATFORMS.md).

## What is in the box

- **Components** (`src/components/`): React Native's core set (View, Text, Image, TextInput,
  Pressable and the Touchables, ScrollView, FlatList / SectionList / VirtualizedList, Modal,
  Switch, WebView, Video, CameraView, …), SVG, and opt-in device APIs in `src/api/` (Linking,
  Clipboard, AsyncStorage, Notifications, Geolocation, …).
- **Graphics in `<Void>`:** `Scene2D` (sprites, tile groups, vector `Graphics` with gradients and
  patterns, masks, animated frames) and `Scene3D` (meshes, lights with shadows, cameras and
  `OrbitControls`, glTF with skinned clips and morphs, particles, decals, lines, 3D labels, LOD,
  render textures, HDR, bloom and tone mapping, `useFrame` on a per-area clock). Shader effects
  are material and renderer props; writing a shader is Void's shader DSL, below the JSX binding.
  Coverage of Void's modules, row by row: [docs/voidComponents.md](docs/voidComponents.md).
- **Style and theme:** `createStyles` checked at compile time, variants, themes
  ([docs/STYLE.md](docs/STYLE.md)).
- **Motion and navigation:** Pulse's `AnimatedValue`, `spring` and `timing`, `LayoutAnimation` and
  `Presence` (`src/motion/`); stack, native-stack, tab and drawer navigators with linking (`src/navigation/`,
  [docs/navigationModel.md](docs/navigationModel.md)).
- **Controls composed from primitives** (Slider, Picker, DateTimePicker): `neon-ui/`, written once
  for every host.

## Status

In active development, not released. The mobile foundation closed on 2026-10-01 (the counter
runs signed on a physical iPhone and Android phone through rotation and resume); current work is
Void's 3D surface, the Raiser bridge and the developer loop. What comes next and in which order:
[docs/ROADMAP.md](docs/ROADMAP.md). Open framework bugs and the gate's known reds on `main`:
[BUGS.md](BUGS.md). What the compiler cannot express yet is a card in
`~/metascript/.inbox/compiler/`, never a workaround here.

## Commands

```bash
msc run examples/counter.ms                  # signals and an effect, no UI
msc run examples/scene3d.ms                  # a desktop window: 3D scene, glTF model, HUD
msc test tests/core/signal.test.ms           # one test file, native; add --target=js for the JS lane
bash tests/run.sh                            # the full gate: macros, apps, native, JS, Chrome, edge
```

`deps/yoga` is a symlink into the sibling `../yoga`; Void, Ion and Pulse are imported from their
sibling checkouts. Contributing, the contracts that need a yes before they change, and the git
model: [CLAUDE.md](CLAUDE.md).

## License

MIT
