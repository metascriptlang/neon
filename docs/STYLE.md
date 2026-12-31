# Neon — Style System Design

**Status**: design settled 2026-07-27. **S1 landed 2026-07-27 (night)**; **S1b landed 2026-07-27
(late night)** — `createStyles` is a real macro (`src/macros/ui/style.ms`): it rewrites each sheet
entry into `styleOf(entry)` so the checker itself does jobs 1-2 of §4 — entry literals get the
excess-property check against `Style` (typo = checker error at the key) and sheet fields carry the
named `Style` type. **The hand-written `Sheet` interface is GONE** (`tests/render/style.test.ms` has
no annotation). Static-sheet guards: an entry that is not an object literal, or any style field whose
value is a call (sheet OR inline `style={{...}}`), is a compile error until S4. Needed one compiler
root fix (recompiler bug051): the macro round-trip dropped ObjectLiteral `keyLocations` and the
excess/duplicate-key diagnostics were location-gated → silently swallowed, dying later in C.
Value normalization (§4 job 3) waits for S2 paint; `@comptime` fold (§4 job 6) is deliberately NOT
done — see the §4 note. Projection caching (§5) landed for the browser: a static sheet entry becomes
one class + one rule (`src/render/sheet.ms`, `HostFeatures.setStyleClass`). A `-d:server` build bakes the
same class and resolves platform blocks as `web` on every backend, because its output is html for a
browser: before, a C server wrote each entry inline and recomputed it per render (−16.9% instructions
on the C bench once baked, measured 2026-10-15), and C and JS servers wrote different pages. A
theme token spells `var(--name)` so swapping a theme changes one variable instead of rewriting any
rule.

**Rule for this file** (same as `BUGS.md`): every compiler capability claimed in §7 is a MEASUREMENT
with the command that produced it. If you can't reproduce it, re-measure and rewrite the row — do
not layer a correction on top of a stale claim.

---

## 0. The bet

> **The author writes CSS-friendly text; the compiler emits native values; the runtime parses nothing.**

Today a style is a string (`"width:200;flexDirection:column"`) that every host re-parses at runtime —
`parseFlexStyle` splits on `;`/`:` and `styleEnum` does string comparisons **per element**. A typo is
silent. The target replaces that with a compile-time-normalized, statically-analyzable IR: colors
become `Color{r,g,b,a}`, enums become ordinals, and typos become compile errors — at **zero** runtime
cost.

---

## 1. The deciding constraint — Neon Studio

Style is not only a developer API. Per `docs/EDITOR.md`, the canvas edits **real source**: the editor
reads the AST and writes back the exact tag. That requirement, not the host, decides the design.

| Constraint from Studio | Rejected | Kept |
|---|---|---|
| Editor reads the **AST**, not runtime values | `style={computeStyle(x)}` as the normal form | static literals are the default form; a function is an explicit escape hatch |
| Editor must know **where a property came from** (shared sheet vs. local override) | `{...base, x}` spread — flattening **destroys provenance** (this reason is independent of the spread codegen bug, §7) | **array layering** `[s.box, {…}]` — layers stay distinguishable |
| Edit mode runs **Raiser**, ship runs **C/JS** — semantics must match | "macro emits host calls directly, no Style value at runtime" (cheapest, but unintrospectable) | **Style is a real runtime value** — introspectable, identical under both backends |

The third row is the important trade: we deliberately give up the theoretical minimum (no style object
at all) to keep the editor able to see what it is editing.

---

## 2. Authoring surface

```ts
const s = createStyles({
  btn: {
    padding: 8,
    backgroundColor: "#334",
    color: "#fff",
    variants: {
      size:  { sm: { padding: 6 }, lg: { padding: 12 } },
      state: { on: { backgroundColor: "#445" } },
    },
  },
  title: { fontSize: 18, color: "#fff" },
});

<button style={s.btn({ size: "lg", state: pressed() && "on" })}>+</button>
<div style={[s.btn, { width: w() }]}>…</div>
//            ↑ sheet entry   ↑ local override (Studio writes here on drag)
```

Two composition forms, both preserving provenance:

- **variants** — named groups selected by name. Borrowed from Unistyles 3.0 (§8); replaces the
  ad-hoc `hover:` state blocks of an earlier draft.
- **array layering** — `[sheetEntry, override]`, later layer wins. This is the Figma model (shared
  style + instance override) and is what Neon Studio manipulates.

Plus one build-time axis, which is not a composition form because nothing survives to compose:

```ts
btn: { padding: 8, when: { web: { padding: 10 }, ios: { padding: 12 } } }
```

- **platform blocks** — the target's block merges over the base fields and every other block is
  dropped at expansion (§4 job 5): a non-target style is not dead weight in the binary, it never
  exists. Unistyles resolves only its web block at build time (`_web`) and hands ios/android to
  RN's **runtime** `Platform.select`; a macro has no such limit.

Breakpoints sit in the same `when` map, named by a bracketed key into a table, StyleX's
`defineConsts` form (decided 2026-10-15):

```ts
export const screen = createBreakpoints({ wide: 900, xl: 1200 });
sidebar: { width: "100%", when: { [screen.wide]: { width: 280 }, [screen.xl]: { width: 400 } } }
```

- **min-width, mobile first.** A block applies at or above its width; blocks are ordered by width at
  expansion, so a wider block wins whatever the source order.
- **the checker sees the key.** `screen.huge` is *"Property 'huge' does not exist … Available: wide,
  xl"*, and `screen.wide` is the number 900 for code that compares widths itself. The macro follows
  `screen` to its `createBreakpoints` call and reads the number; a width or a block field it cannot
  read at compile time is an error naming it.
- **one IR, two resolutions.** The entry carries its blocks as `media`. On a host with a stylesheet
  the class rule holds them as `@media (min-width:900px)`, so server markup lays out at every width
  before any script runs. Everywhere else (native, Void, terminal, an inline web style) the apply
  site binds the style to the window width and applies every block the width reaches
  (`resolveMedia`); on the server that is the window the render published, else width 0, the base.
- **layering keeps the blocks.** In `[sheet.sidebar, over]` every field `over` sets masks the
  sidebar's blocks, and `over`'s own blocks follow, so the later layer wins at every width. A merged
  layer has no class, so on the web it resolves inline against the window: server markup carries
  the published width's result, not a media query, and hydrate corrects it at the real width. A
  page that must not shift uses the sheet entry directly, whose class rule holds the `@media`.
- **a shared base is a spread.** Entries that differ only in a block share their base fields as
  `{ ...FRAME, when: { … } }` with `const FRAME: Style = { … }`; the macro reads the const into
  the entry, so each class rule holds the base too. A spread it cannot read is an error.
- **cost where unused.** A block is a `StyleBlock` (the table's fields plus `fromWidth`, a field
  `Style` lacks, so `Style` stays acyclic). Resolving, layering and the window binding live in
  `src/render/breakpoints.ms`, which installs them into `style.ms` and `bind.ms` when imported, the
  way `svg.jms` installs its writer; an app that never calls `createBreakpoints` links none of it
  and no window signal. Until it is installed, a style carrying `media` throws naming the missing
  table.

**Naming rule — the grouping follows who decides.** `when` holds every override the ENVIRONMENT
selects (build target and breakpoints today; `hover`, `focus`, `pressed`, dark mode as they land) and
the caller passes nothing for; `variants` holds what the CALLER selects at the use site, so it stays
a bare data key. That a platform is resolved at build time while `hover` is continuous is an
implementation fact, not a spelling difference — which is why both live under one key.

The surveyed alternative was the `_hover`/`_web` sigil of Panda, Chakra and Unistyles, where `_`
marks "condition, not property" (Panda ships ~100 such names, including media queries and attribute
selectors). It was rejected on reading: a sigil interleaves conditions with real properties in one
flat list, so recovering the unconditional base style means classifying every key by its first
character. Grouping keeps the base intact — the same reason every one of those libraries groups
`variants` instead of spelling it flat. The cost is that a Panda-trained reflex types `_hover`; that
is worth a suggestion in the diagnostic. Bare condition names also stay reusable if the value-position
form (`padding: { base: 8, ios: 12 }`, Panda's concise form and StyleX's only form) is added later.

The platform set is closed (`web`/`ios`/`android`/`macos`) and validated —
`when: { iso: … }` reports *"unknown platform 'iso' … available: web, ios, android, macos"*. Opening
it to arbitrary `-d:` flags needs the define table exposed to macro expansion, a compiler feature not
built; `_hover`/`_before`/`_classNames` inside `web` is where the browser CSS work lands, also not
built.

---

## 3. The Style IR

`Style` lives in the **render layer** and must **not** import Yoga, void, or any host type.

- **Flat**, one vocabulary: layout + paint + text + transform. No `ViewStyle`/`TextStyle` split.
  The Nim original (`src/core/style.nim`) and React Native both split; it is a known annoyance, and
  it is unnecessary here because each host projects the subset it understands anyway (§5).
- **`T | null` means unset.** Matches `yoga/src/style.ms:FlexStyle`. Do **not** wait for `Partial<T>`
  — it is not shipped (§7).
- **Dimensions are `number | string`** — bare number = points, `"50%"` = percent, `"auto"`. Same
  convention as `FlexStyle`, so the layout subset maps 1:1.
- **Colors are authored as strings** (`"#334"`) and normalized to a native color value by the macro.

---

## 4. What the macro does at compile time

`createStyles` is a **macro, not a function**. The reason is not aesthetics: `Partial<T>`, `Record<K,V>`
and mapped types are all marked *(planned)* in `recompiler/docs/LANG.md` — **the type-level route is
closed**, while metaprogramming is shipped. MetaScript substitutes macros for type-level programming.

Six jobs, all at expansion time:

1. **Validate property names** against `Style` → `widht: 200` is a compile error.
2. **Synthesize a named sheet type** so `s.titel` is a compile error with suggestions (§7 proves the
   diagnostic quality: *"Property 'titel' does not exist on type 'Sheet'. Available: box, title"*).
3. **Normalize values** — `"#334"` → color literal, `"column"` → enum ordinal. Runtime parses nothing.
4. **Split static from dynamic** — literal fields fold into a constant; fields whose value reads a
   signal become fine-grained effects (§6).
5. **Strip non-target platform blocks** — dead style data never reaches the binary.
6. **Fold the result with `@comptime`** so the sheet is a constant, not runtime construction.

> **S1b note on job 6 (measured decision):** the fold is deliberately NOT done. `@comptime` replaces
> the block with plain literals, and a plain object literal is ANON-typed — exactly the shape the
> repr gate rejects against `Style` (probe A's failure mode). Folding would therefore destroy the
> typing the styleOf rewrite exists to create. The sheet is a module-scope const: it is constructed
> once per program already, so the fold buys one-time init at the cost of the type system. Revisit
> only when `@comptime` propagates result types (planned compiler enhancement).

---

## 5. The host seam — `asX` protocol, not a Host method

Core defines `Style`. Each host declares the projection **in its own module**:

```
                     Style  (portable IR, knows no platform)
                       │
   ══════ asX convention-based dispatch — checker inserts the call ══════
        │                        │                         │
  void host module        terminal host module       browser host module
  asFlexStyle(this Style) asTerminalStyle(this …)     asCss(this Style)
        │                        │                         │
  layout → yoga applyStyle   color/bold only          real CSS classes
  color  → Node2D.color      (no flex at all)
  bg     → rect fill
```

**Which host carries which field.** `styleTable` in `src/macros/style/fields.ms` is the support
matrix: one row per field, one column per host. A host column reading `ignore` means that host
accepts the field and drops it, so the same `Style`
builds everywhere and only the browser paints it. As of 2026-10-27 the yoga hosts (native, Void)
lay out none of the start/end edges, `inset`, the per-side border widths, and lay out the web-only
`position` (`fixed`, `sticky`), `overflow` (`auto`; `clip` lays out as `hidden`) and `display` (`block`, `inline`, `inline-block`, `inline-flex`)
values as unset; the browser maps React Native's `*Horizontal`, `*Vertical`, `*Start`, `*End` and
`start`/`end` to the logical CSS properties (`cssProperty` in the same file).

CSS Grid (`display: "grid"`, `gridTemplateColumns/Rows`, `gridAutoColumns/Rows`, `gridAutoFlow`,
`gridTemplateAreas`, `gridArea`, `gridColumn/RowStart/End`, `justifyItems/Self`, `order`, `boxSizing`)
has no React Native counterpart, so the keys are CSS's. Track lists are Yoga's typed values
(`GridTemplate`, `GridTrack`, `GridTemplateAreas`, `yoga/src/style.ms`): the yoga hosts pass them to
Yoga, the browser and the string renderer write CSS text (`gridTemplateText` in `src/render/css.ms`),
the terminal ignores them like every layout key. A track list cannot travel the per-property channel
(`StyleValue`) or a `createStyles` sheet, so those refuse it by name; set it in the element's style object.

Why this rather than adding `applyStyle(node, Style)` to the `Host` interface: the interface version
forces **every** host to implement it and forces core to anticipate the projection. The protocol
version is opt-in per host, keeps core blind to platforms, and gives N vocabularies × M hosts = **N+M**
— the same ladder `recompiler/docs/PROTOCOLS.md` already shipped for serialization.

> **CORRECTION (2026-07-28, S2).** The either/or above is wrong, and shipping it that way cost a
> segfault. Mount code is generic over `Host` — at that call site there is no static host type, so
> `asX` **cannot** dispatch. The two mechanisms are layers, not rivals:
> **`Host.setStyle` is the seam** (dynamic, one entry point the renderer can call) and
> **`asX` is the projection inside each host's `setStyle`** (`asFlexStyle` for void, `asTerminalStyle`
> for terminal, `applyCss` for browser). The §5 objection — "the interface version forces every host
> to implement it" — turned out to be the *feature*: S1 added `setStyle` to `Host`, terminal and
> browser silently didn't implement it, and MS had no conformance check, so the omission became a
> NULL function pointer (`git show c00bd2b:BUGS.md`, 2026-07-28). The compiler now rejects a missing function-typed
> field, which is what makes this layering safe to rely on.

**Projection is cached per sheet entry.** A sheet entry is a constant, so each host projects it once
and reuses it across every element that references it. On a host with a stylesheet the entry reaches
a node as its class whether the element is a tag or a component (`View`, `Text`), so server markup
carries the class rather than an inline copy; a merged or computed style stays inline
(`src/render/bind.ms` `bindStyleAll`). The macro bakes the rule from values it can fold at
expansion: literals, a negative, a `const` (same module or imported, followed to its initializer),
number arithmetic, string `+`, and a theme token (a string token inside a concatenation spells
`var(--x)`). An entry holding any other value (a `let`, a call, a number token inside arithmetic or
text) gets no class and stays inline whole (`createStyles` in `src/macros/ui/style.ms`;
`tests/style/styleFold.test.ms`).

**What the class path buys (2026-11-03).** Mount script for 2000 `View`s with 6 fields, Chrome on m1m,
`--release`, median of 11 on each of 3 pages (within 5%), neon tree `637f5836`:

| CPU | one sheet entry (class) | `[a, b]` (inline) | the same two merged by hand into one entry | `{{…}}` (inline) |
|---|---|---|---|---|
| x1 | 2.4 ms | 5.6 ms | 2.4 ms | 5.2 ms |
| x4 | 10.0 ms | 24.2 ms | 10.1 ms | 22.4 ms |

Style and layout time is equal within about 8%. Classes composed at run time the way StyleX's `styleq` does
mount as fast as one class (1.7 ms at host level). Recolouring all 2000 costs 0 ms of script through a
rule and 3.3 ms inline. The inline cost is mostly `applyCss` writing the whole style; an inline path that
writes only the fields set has not been measured, so these numbers do not yet show that composing classes
beats a better inline path.

**The sheet is written through CSSOM, one `@media all{…}` group per rule id** (`flushSheet` in
`src/platform/browser/dom.jms`). Registering 300 rules while 2000 nodes mount, Chrome on m1m, median of 11,
3 pages, a standalone page that isolates the write strategy (2026-11-08):

| CPU | way | register script | style + layout | style after a theme swap |
|---|---|---|---|---|
| x1 | rewrite `textContent` per rule | 3.0–3.4 ms | 2.4 ms | 1.9 ms |
| x1 | one group per id | 1.2–1.3 ms | 2.5 ms | 2.1 ms |
| x1 | each rule on its own, split by a scratch sheet | 2.5 ms | 2.5 ms | 2.1 ms |
| x4 | rewrite `textContent` per rule | 12.3–14.3 ms | 10.5 ms | 8.2 ms |
| x4 | one group per id | 5.2–5.5 ms | 10.5 ms | 8.9 ms |
| x4 | each rule on its own, split by a scratch sheet | 10.9 ms | 10.7 ms | 9.0 ms |

Rejected: ungrouped rules, twice the script for no gain in style time. Accepted cost: the recalculation
after a theme swap is about 10% slower with either CSSOM way, so the group is not its cause. A run at host
load 18 showed the group 13% slower in style and layout; the quiet rerun did not.

**Native transform projection (2026-10-06).** This slice keeps the existing string transform
IR rather than introducing a second core style value representation. The compile-time-only
normalization goal above is not a guarantee for native string transforms: see
`src/platform/native/contract.ms` `nativeTransform` and `src/platform/native/host.ms`
`applyPaint` for the accepted grammar and per-node cache. Layout does not parse transforms.
Unsupported native shapes are errors, not silently ignored paint.

The reference is RN `VirtualizedList.js` `styles.verticallyInverted` /
`styles.horizontallyInverted` and `ScrollViewStickyHeader.js`'s translated wrapper. Paint
must leave Yoga frames and scroll content offsets logical; UIKit's transformed views use
bounds size plus centre, preserving `bounds.origin`. Browser `onLayout` likewise reports
logical coordinates instead of the transformed bounding rectangle.

Native transform/layout contracts are pinned in `tests/platform/nativeHost.test.ms`;
the measurement consumer below has a rebuilt UIKit fixture. An old installed phone
binary cannot certify changes to these adapters.

**Layout and window measurements.** Public primitive refs use `ElementHandle`
(`src/render/measure.ms`); intrinsic lowercase JSX refs stay platform-native.
The coordinate policy follows RN `ReactCommon/react/renderer/dom/DOM.cpp`
`measure` / `measureInWindow` / `measureLayout` at `693e9628e8c18cbb37e587a568e948a55f3180e3`:
window bounds include scroll and transforms; ancestor layout excludes both; `measure`
answers the layout origin in the parent beside the window frame.
`onLayout` remains parent-local layout, not a movement notification. Geometry is
an unclipped axis-aligned bounding box, not visibility or a pixel readback.

Queries answer before the call returns, as Fabric's do. Receiving a ref does not
establish layout readiness: a node not laid out, unsupported by its host or unmounted
answers zeros (`measureLayout` calls `onFail`), with a debug-build warning naming the
call. The host capabilities underneath (`Host.measureInWindow` / `measureLayout`) keep
the distinct `MeasureError`, which pressability relies on. Disposal does not retarget
stale handles to replacement elements. Native window queries read current view
geometry, not an animation presentation layer. See `tests/render/measure.test.ms`,
`tests/components/measurement.test.ms` and `tests/platform/nativeMeasurement.test.ms`.

Browser ancestor layout currently has CSSOM integer precision (`offsetLeft` /
`offsetWidth`); window bounds retain DOM rectangle fractions. Native layout uses
Yoga's precision. This is not exact subpixel parity: applications needing it
require a different, independently proven DOM layout-coordinate strategy.
Subtracting transformed viewport rectangles is not that strategy: ancestor
scale doubles the local offset. Border/static-wrapper/scroll/scale controls and
the rounding ceiling are pinned in `tests/browser/measurement.test.ms`; real
UIKit conversion is exercised by `tests/ios/measurement/app.ms` and its driver.
Relative-only rectangle comparisons would cancel a missing window origin, so the
driver also compares public window coordinates with `XCUIElement.frame`.

**Sticky-list reference boundary.** RN `VirtualizedList.js`
`_ensureClosestStickyHeader` retains the nearest preceding header outside the
ordinary window; `ScrollViewStickyHeader.js` owns the collision interpolation.
The corresponding Neon boundary is `FlatList` / `stickyTranslation`, pinned by
`tests/components/list/sticky.test.ms`, `tests/browser/flatList.test.ms` and the
native sticky press case in `tests/platform/nativeHost.test.ms`.

Native stacking follows RN `UIView+React.m` `reactZIndexSortedSubviews`: stable
equal-z sibling order and a cheap unsorted path when all z values are zero.
Paint order must not become Yoga child order or detach a retained view, because
scrolling and restacking must preserve the active press. On actual reparenting,
detach the existing Yoga node before the next layout pass: a new parent can be
visited before its old parent, so rebuilding logical children alone does not
release Yoga's single-owner constraint.


---

## 6. Reactivity — static on the node, dynamic through effects

This mirrors a pattern `src/render/node.ms` already established: `text` (static) vs `dynText` (reactive
thunk). Style follows the same shape rather than introducing a new concept:

- static, merged, normalized sheet data → written once at mount (`applyStaticStyle`)
- a field reading a signal → one effect updating **exactly that property** on the host node

No re-render, no whole-style re-apply, no diffing.

### Design commitment: a dependency is never missed

The macro decides "is this field dynamic?" by asking the **checker** whether the expression reads a
signal — never by pattern-matching syntax. This is not a stylistic preference: it is the specific
failure mode Unistyles 3.0 ships with (§8), documented on their own *"Why my view doesn't update?"*
page — a Babel plugin outside the compiler must guess, and it guesses wrong on "custom syntax not
covered by the plugin". A macro inside the compiler knows.

> **S4a note (measured decision, 2026-08-17):** shipped detection is `isReactiveExpr` — a **call-based
> syntactic** test, not a checker query. It is sound here for a reason specific to Neon: a signal is
> read by CALLING it (`count()`), the same rule attributes and children already use, so a field that
> reads a signal always contains a call. The test can therefore only produce false **positives** (a
> pure call like `Math.round(4)` gets a needless effect — one wasted computation, never a wrong
> pixel), never false negatives. What sinks Unistyles is the opposite error: a missed dependency, so
> the view never updates. The semantic route (ask the checker via `nodeType`/A4) stays the escape
> hatch and becomes REQUIRED the moment a signal can be read without a call — a props proxy, an
> implicit getter, a `styleOf` alias. Revisit then, not before.

---

## 7. Measured compiler facts (2026-07-27)

Each probe was built in its **own directory** — running them in parallel against a shared `/tmp/out`
produced a spurious `undefined symbol` from another probe's module. Isolate by directory — the
object cache is fingerprint-keyed, so wiping it is never the fix (`CLAUDE.md` §Commands).

| Capability | Result | Probe |
|---|---|---|
| **`asX` protocol dispatch** | ✅ printed `PROTO-DISPATCHED` | `useFlex(s)` where `s: Style`, `Flex` expected, with `function asFlex(this s: Style): Flex` in scope |
| **`@comptime` fold** | ✅ printed `COMPTIME-FOLDED` | `const SIZE = @comptime { return 4 * 1024; };` then `SIZE === 4096` |
| **Named-field sheet + suggestions** | ✅ `Property 'titel' does not exist on type 'Sheet'. Available: box, title` | `interface Sheet { box: Style; title: Style }`, then `styles.titel` |
| **Excess-property check on object literals** | ✅ `'widht' does not exist in type 'S'` | `const bad: S = { widht: 5.0 as float32 };` |
| **Missing field on `T \| null` interface** | ✅ accepted — absent field = unset | `const ok: S = { width: 5.0 as float32 };` with `height` omitted |
| **Object spread `{...base, x}`** | ❌ **C codegen bug** — checker passes, C fails: `no member named 'dotdotdot_' in 'struct Style'` | `const merged: Style = { ...base, height: 20.0 as float32 };` |
| `Partial<T>` / `Record<K,V>` / mapped types | ❌ not shipped — `LANG.md` marks them *(planned)* | — |
| JSX attribute carries an expression Node | ✅ per `LANG-JSX.md` — `jsxAttrValue` is a `Node`; `style={s.box}` already parses | `src/macros/ui/element.ms` classifies attrs since D2: string literal → `attr`, `on*` → `evt`, any other expr → `dynAttr` thunk |
| **Excess-property check through a macro-emitted call** (2026-07-27 late night) | ✅ since recompiler bug051 — `keyLocations` survive the macro round-trip, and the excess/duplicate diagnostics fall back to the literal's location instead of being swallowed. Pre-fix this died at the C layer (`no member named 'widht'`) | `probe/style_neg.ms` (deliberate-red), recompiler `src/test/fixedbugs/bug051.ms` |
| **Macro `error(msg, node)` diagnostics** | ✅ fires once, exact location, `Macro 'name':` prefix | `createStyles`/`element` static-style guards, `probe/style_neg.ms` |

The spread row is a genuine compiler bug and belongs in the handover card. It does **not** block S1; it
blocks the composition work in S3. Note that array layering was chosen over spread for provenance
(§1), so this bug is not the reason for that choice.

---

## 8. Prior art

| Source | What we take | What we reject |
|---|---|---|
| **Nim Neon** (`~/projects/neon/src/core/style.nim`) | the named-sheet idea; platform override blocks | `Table[string, NeonStyle]` built at **runtime**; `ViewStyle`/`TextStyle` split; `Option`/`some()` wrapping (MS uses `T \| null`) |
| **Unistyles 3.0** | **variants + compound variants**; breakpoints/media queries; a runtime object (`rt`: insets, dimensions, orientation, fontScale); web host emitting real CSS classes | its machinery — see below |
| React Native | array layering; `number \| string` dimensions | runtime array flattening; the style-type split |
| Solid.js | fine-grained per-property updates | whole-object recreation inside an effect |

**On Unistyles specifically** — it is the same architecture (compile-time analysis + fine-grained
native updates, no re-render), reached independently. The difference is substrate: it needs a **Babel
plugin** (JS has no macros), a **C++ core + Nitro + JSI on Fabric** (JS cannot touch the shadow tree
cheaply), and a **closed 16-entry dependency enum** (React has no signals). Neon gets all three from
the language and the existing reactive runtime, and additionally normalizes values at compile time —
Unistyles still parses colors and enums in C++ at runtime (its own claim is "<0.1 ms per StyleSheet",
i.e. > 0). "No re-render", their headline, is Neon's default.

**How the web references keep a sheet**, read 2026-11 for the class path and for rewriting a live rule:

- React Native Web `f1b5322`: `dom/createOrderedCSSStyleSheet.js:20-90` (ordered groups, deduplicated by
  selector), `dom/createCSSStyleSheet.js:17-20` (reuses the served tag).
- StyleX `5a419da`: atomic classes, merged at run time by `styleq`.
- Unistyles `bfc3816`, `packages/unistyles/src/web`: `css/sheet.ts:57-265` (CSSOM groups with `@media all` as the
  base, a rule inserted before the one it replaces is deleted, the served tag adopted at 73-81),
  `css/state.ts:35-41,189-214` (hydration), `registry.ts:157-202` (a hash per merged combination, and
  collection of unused rules), `shadowRegistry.ts:134-150` (a class that stays while its rule is rewritten).

---

## 9. Roadmap

Each stage ends green. TDD: red test first.

| Stage | Scope | Blocked by |
|---|---|---|
| **S1** | flat `Style`; minimal `createStyles` macro (validate names, synthesize sheet type, fold constant); `VNode.style`; void host `asFlexStyle` reusing `yoga applyStyle`. Keep the legacy string path working. | — |
| **S2** | paint + text: `backgroundColor` (void rect fill, terminal bg), text color/size. Cross-host test. | S1 |
| **S3** | ✅ array layering + ✅ variants; compile-time merge when all layers are static. | spread codegen bug (§7) once runtime merge is needed |
| **S4** | ✅ reactive style fields via the element macro's attribute classification (the Phase 2 debt — same feature); ✅ platform blocks (§2); ✅ theme tokens, static half — `createTheme` bakes one `:root` rule and `createStyles(theme => …)` spells each token `var(--name)`. Runtime theme switching still open. | S3 |

Deferred, in rough priority order: token categories so a token can be unitless (a bare number is
always `px` today, so `opacity`/`flex` tokens cannot be expressed),
runtime object (`rt`), pseudo-states beyond variants, animation (Nim had `AnimationDemo`).

> **variants LANDED 2026-09-02.** An entry carrying `variants` expands to an arrow taking a selector
> (`s.btn({ size: "lg" })`); each group contributes one ternary chain merged over the base through
> `mergeStyle`, so a selection drops `cssId` and takes the inline path — a one-off combination, the
> same rule a merged layer array follows. A selector key or variant name that does not exist is a
> checker error at the call site. Because a selection is a CALL, the element macro routes it through
> the new whole-style channel (`bindStyleAll` → one effect calling `host.setStyle`): per-property
> precision is impossible when a deselected field must fall back to an earlier layer. A static
> selection pays that same effect once and never re-fires — the §6 false-positive trade, by design,
> and it means a called style reaches the host at MOUNT, inside that effect. The exception is a
> field the motion signals own (`signals.style(slot)`): on a host with `setStyleProp` the layer is read
> untracked, and after each merge one child effect per animated key that still wins writes just that
> key per frame; the next run of the whole-style effect disposes them.
>
> The `pressed() && "on"` spelling in §2 is blocked by a C codegen bug (`boolean && string` emits a
> bool-cast of the string, the handover card); use the ternary form until it closes. Wiring the reactive
> selector also uncovered and fixed a compiler bug of its own — a fitted optional argument froze into
> its Maybe carrier while crossing the macro wire, which C rejected at clang and JS silently
> mis-evaluated (`NIM-REF` row 157, corpus `751-macroArgMaybeFit.ms`).

---

## 10. Files this touches

| File | Change | Note |
|---|---|---|
| `src/macros/ui/style.ms` | the macro — real since S1b (styleOf rewrite + static-sheet guards) | |
| `src/render/style.ms` | **new** — the `Style` IR | must not import Yoga or any host |
| `src/render/sheet.ms` | **new** — the CSS rule registry, replace-by-key | `mountSheet()` prints it as one block for SSR |
| `src/render/css.ms` | **new** — `styleToCss`, the runtime spelling for a `style="…"` attribute | pinned against the macro's baked rule in `ssrStyle.test.ms` |
| `src/macros/ui/theme.ms` | **new** — `createTheme` bakes one `:root` rule; `themeOf` registers it | the arrow in `createStyles(theme => …)` is a marker, not a runtime fn |
| `src/render/node.ms` | `hostElement` takes the style thunk | ⚠ **sacred file** — API change, needs sign-off |
| `src/render/bind.ms` | `applyStaticStyle`, `bindStyleProp`, `bindStyleAll` — the three style channels | shared by both emission tiers and the hand-written builders |
| `src/platform/void/host.ms` | add `asFlexStyle`; keep `parseFlexStyle` for the legacy string path | |
| `src/platform/terminal/host.ms` | add `asTerminalStyle` | S2 |
| `src/macros/ui/element.ms` | route `style={…}` to the typed channel | ⚠ sacred |
