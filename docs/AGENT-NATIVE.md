# Agent-native — what a coding agent can see and do in a running Neon app

An agent builds a UI well when it can write it in a language it already knows, run it, see it,
drive it and read why it failed, without sleeping on timers or guessing from a blank screen.
Exact (Expo, Charlie Cheever, 2026-11) calls this "agent native"
([preview](https://ccheever.expo.app/), [docs](https://exact.expo.dev/docs/start.md)). Code anchors
below are in the local checkout `~/projects/exact` at `23b696170`; the workflow commands are from
the online `docs/start.md` read on 2026-12-18, which is newer than that checkout. Neon supports the same loop.
This page maps each of Exact's agent concepts onto the Neon mechanism that carries it, and says
what Neon does not have yet.

## Where Neon and Exact differ on purpose

- **Authoring language.** Exact invented Contract, a constrained language, and teaches it to the
  agent through its compiler's errors, because no model has it in its weights. Neon keeps the
  language models know best, TypeScript and JSX with React Native's components, and moves the
  checking Contract gets from its constraints into [MetaScript](https://metascriptlang.org)'s
  compiler and Neon's macros.
- **Who serves the agent.** Neon holds the primitives in the app: a held clock, scoped
  inspection and input, frame capture, the control channel. The agent-facing tool surface (an
  MCP server that an agent such as Claude Code calls) is Alloium's, built on these primitives:
  `~/metascript/alloium/docs/MCP.md` (`scene`, `look`, `interact`, `run`, `log`).

## The README's tools and what carries them

The README names each agent tool as a TypeScript call. The done ones run on these today;
"socket" is the control channel (`src/devtools/control.ms`, `docs/DEVTOOLS.md`), the rest are
in-process calls an embedding tool such as Alloium's MCP server makes.

| tool | socket method | in-process |
|---|---|---|
| `getTree()` | `tree` | `scopeTree` (`src/devtools/scope.ms`) |
| `captureFrame()` | — | `scopeCapture` |
| `press(target)` | `press` | `scopePress` |
| `typeText(text)` | `type` (Void windows) | `scopeType` |
| `drag(points)` | — | `scopeDown`, `scopeMove`, `scopeUp`, `scopeCancel` |
| `scroll(dx, dy)` | — | `scopeScroll` |
| `elementFromPoint(x, y)` | — | `scopeHitAt` |
| `getState()` | `components` | `refreshMounted` (`src/render/refresh.ms`) |
| `version()` | — | `scopeVersion` |
| `clock.hold()`, `clock.advance(ms)`, `clock.release()` | — | `holdNativeClock`, `advanceNativeClock`, `releaseNativeClock` (`src/animation/nativeClock.ms`); `motionSettle` (`src/motion/settle.ms`), `imagesLoading` (`src/render/imageLoads.ms`), `appSounds` (`src/api/soundTable.ms`) |
| `subscribe(listener)` | `subscribe` | `NEON_EVENTS`; `msc run --hcr --events` for the build |

## Concept by concept

| Exact | in Exact | in Neon | limit |
|---|---|---|---|
| The agent owns the clock: advance time, then read, instead of sleeping | `clock settle`, `clock data`, `clock until state …` (`docs/testing.md` §Waiting; `host/web-js/agent.js` `case 'clock'`) | `src/animation/nativeClock.ms` `holdNativeClock` / `advanceNativeClock` / `releaseNativeClock` over `std/clock`: timers and `performance.now()` stop, frames run on the held grid `heldAt + k * 1000 / 60`. The Raiser guest has the same pair (`src/platform/raiser/native.ms` `holdGuestClock`, `advanceGuestClock`). `motionSettle` (`src/motion/settle.ms`) and `imagesLoading` (`src/render/imageLoads.ms`) say what is still moving or decoding before a read | debug builds on the C backend only, as `std/clock` is; the browser has no held clock |
| Read the UI tree with layout | `tree` (`agent.js` `case 'tree'`) | control channel `tree`: tag, text, value, focus, pressable, frame in logical pixels (`docs/DEVTOOLS.md`); `scopeTree` with walk limits for one subtree of a Void area, and `scopeVersion` to tell whether anything changed since the last read (`src/devtools/scope.ms`) | the tree carries no accessibility fields |
| Read app state | `expect state …`, state reads in a drive | control channel `components`: each mounted refresh boundary and the values it keeps | only what `refreshState` / `refreshKeep` keeps, not every signal |
| Drive input the way a person does | `tap`, `type` | control channel `press` (by id or `text:`), `type`; in a scope `scopePress`, `scopeDown` / `scopeMove` / `scopeUp` / `scopeCancel` (a touch contact held across calls, its moves carrying event times so a drag or a fling runs on the held clock), `scopeType`, `scopeScroll`, `scopeHitAt`. Input goes through the host's own input path, so what it proves holds for a person, and each refusal names its reason (`DevRefusal`) | the native host has no `type` yet (`docs/DEVTOOLS.md` §Limits); scopes open on Void areas only |
| Screenshots | `screenshot`, `check` | `scopeCapture`: the area's next drawn frame, numbered per area, with its pixels readable (`tests/device/frameCapture.ms`) | Void areas only; no video, no comparison against a reference image |
| Live edits that keep state | Contract changes in 10–20 ms, state kept | `msc run --hcr` reloads an edit into the running app on every target; the `refresh` event says what was kept, rebuilt and remounted (`docs/DEVTOOLS.md` §Events) | an edit-to-screen time under 1 s is still open (`docs/ROADMAP.md` §Developer loop) |
| Logs and build results as data | `logs` with a cursor (`agent.js` `case 'logs'`) | JSON Lines events from the app (`NEON_EVENTS`) and from the watch build (`msc run --hcr --events`: `build.done`, `build.failed` with diagnostics) | — |
| Errors that teach the rule the agent broke | Contract's compiler errors | the checker and the UI macros refuse at compile time, naming the mistake and, where one exists, the form to write: `a .map row that takes an index is written <For each={xs}>`, `<Badge> has no prop 'lable'`; 76 such programs pin the messages (`tests/macros/run.sh`), a misspelt route name among them | — |
| Run code inside the app | — | Alloium's `eval` through the Raiser VM | the control channel's own `eval` waits on a compiler card (`docs/DEVTOOLS.md` §Build events and eval) |

## Not in Neon yet

Each is something Exact has and Neon does not; none is scheduled until an app needs it.

- **One `verify` command** that builds, runs the tests and judges every screen a test ends on in
  light and dark, at two widths and at the largest text size, and reads the accessibility tree
  for unnamed or unreachable controls (online `docs/start.md` §The workflow, `verify`).
- **An accessibility tree for the agent** (`tree --ax`).
- **Comparing a screen with a reference picture node by node** (`screenshot … compare …`,
  `docs/start-here.md`).
- **A first screen baked into the build**, drawn before any app code runs. Neon renders ahead of
  time on the web only (`src/render/ssr.ms`, `hydrate.ms`).
- **Actions an outside agent calls**: Exact's `tool` lines, which Siri, Shortcuts or a browser's
  agent invoke.
- **The browser**: under `when (js)` the event file is off and no control channel is served.
