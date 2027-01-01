#!/bin/sh
# Neon test gate — every test file of tests/ and neon-ui/tests/ but the browser ones and the *Server.test.ms files runs
# native, then --target=js. The *Server.test.ms files run in the SSR lane under -d:server, the
# one build with a server renderer. Then the browser lane in real Chrome, then the edge lane in workerd.
# js-lane skips: tests/style/style.test.ms, tests/style/styleDirectionVoid.test.ms, tests/platform/void.test.ms, tests/platform/voidPark.test.ms, tests/platform/voidWoken.test.ms,
# tests/platform/voidInput.test.ms, voidFont.test.ms, canvasFont.test.ms, voidActivation.test.ms, windowHost.test.ms and sokolInput.test.ms import the Void platform
# host, a C-only sibling repo; tests/platform/ionAudio.test.ms, ionAppServices.test.ms, ionCursor.test.ms and ionStorage.test.ms import Ion's runtime, C-only;
# tests/api/sound.test.ms renders through OfflineAudioContext, which node lacks: a page's sound is tests/browser/soundTap.mjs;
# tests/platform/windowsLayerCurve.test.ms links a C++ fixture;
# tests/platform/native<Name>.test.ms files link the native host against a C mock bridge.
# tests/platform/raiserBridge.test.ms embeds the compiler to run a Raiser guest: C-only, and --tests-in-dir keeps the compiler's own tests out.
# tests/animation/nativeClock.test.ms reads std/clock, a C module.
# tests/browser is bound to a real DOM: it has no C lowering and no `document`
# under node, so it runs only through tests/browser/run.sh.
# The macOS window and GPU programs run apart in tests/darwin.sh, so this gate takes any host
# (run-remote.sh with no platform flag) and only that script takes a Mac (run-remote.sh --mac).
# The page on a Void canvas runs apart too, in tests/canvas.sh, because it needs emscripten.
# The native files are built as one index and --tests-isolated runs each file in a process of its own. The
# tests/platform/raiser* files are an index apart: they link the compiler, 6 minutes of build. So is nativeLibraryLink:
# it links the real desktop bridge, which the other files mock.
# GATE_SHARD=raiser runs only that index. GATE_SHARD=k/n runs only the other test files whose 0-based index is k modulo
# n, natively and in JS; GATE_SHARD=lanes runs only the lanes beside them. The shards 0/n to n-1/n, raiser and lanes
# together are the whole gate, on as many hosts. GATE_FILES names the test files to run in place of all, GATE_GUESTS the
# tests/platform/raiser* ones and GATE_LANES the lanes, an empty list for none, and GATE_BROWSER what the browser lane
# runs; tools/reached.py names what a change reaches and tests/land.sh runs it.
MSC=${MSC:-msc}
cd "$(dirname "$0")/.."
files=$(printf '%s\n' ${GATE_FILES:-$(find tests neon-ui/tests -name "*.test.ms" -not -name "*Server.test.ms" -not -path "tests/browser/*" -not -path "tests/platform/raiser*" | LC_ALL=C sort)})
guestFiles=$(printf '%s\n' ${GATE_GUESTS-$(ls tests/platform/raiser*.test.ms)})
guests=0
lane() { case " ${GATE_LANES-$1} " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
case "${GATE_SHARD:-}" in
"") lanes=1; [ -n "${GATE_FILES:-}" ] && [ -z "${GATE_GUESTS:-}" ] || guests=1 ;;
lanes) lanes=1; files="" ;;
raiser) lanes=0; files=""; guests=1 ;;
*/*)
	lanes=0
	files=$(echo "$files" | awk -v k="${GATE_SHARD%/*}" -v n="${GATE_SHARD#*/}" '(NR - 1) % n == k')
	;;
*) echo "GATE_SHARD=$GATE_SHARD is neither k/n, raiser nor lanes" >&2; exit 2 ;;
esac
if [ $lanes = 1 ]; then
	for d in tests/browser tests/edge; do
		lane "$(basename "$d")" || { [ $d = tests/browser ] && lane edge; } || continue
		[ -d "$d/node_modules" ] || npm install --prefix "$d" || { echo "npm install --prefix $d failed; the lane in $d cannot run" >&2; exit 2; }
	done
fi
fail=0
if [ $lanes = 1 ]; then
	if lane macros; then tests/macros/run.sh || fail=1; fi
	if lane layers; then tests/navigation/layers.sh || fail=1; fi
	if lane apps; then tests/apps/run.sh || fail=1; fi
	if lane refresh; then tests/refresh/run.sh || fail=1; fi
fi
# buildOnce <name> <files> <msc flag>...: the files as one index, linked once, each then run in a process of its own.
buildOnce() {
	name=$1; index=.gate-$1.ms; list=$2; shift 2
	[ -n "$list" ] || return 0
	echo "$list" | sed 's/\(.*\)\.ms$/import ".\/\1";/' > "$index"
	echo "== native $name: $(grep -c . "$index") files, one build"
	VOID_DUMMY_FRAMES=1 "$MSC" test "$@" "$index" --tests-in-dir --tests-isolated || fail=1
	rm -f "$index"
}
DUMMY='platform/(sokolCanvas|raiser[A-Za-z0-9]*)[.]|render/scene3d(Clip(Morph|Pointer)|Precompile|Line|Decal|Assets|Still)[.]'
if [ $guests = 1 ]; then buildOnce guests "$guestFiles" --release --lto=off -d:voidDummy -j4; fi
LINK='platform/nativeLibraryLink[.]'
SHAPER='platform/voidShaping[.]'
buildOnce host "$(echo "$files" | grep -vE "$DUMMY|$LINK|$SHAPER")"
buildOnce link "$(echo "$files" | grep -E "$LINK")"
buildOnce shaper "$(echo "$files" | grep -E "$SHAPER")" -d:voidShaper
buildOnce dummy "$(echo "$files" | grep -E "$DUMMY")" -d:voidDummy
for f in $files; do
	case "$f" in
	*style/style.test.ms | *style/styleDirectionVoid.test.ms | *platform/void.test.ms | *platform/voidLayout.test.ms | *platform/voidInput.test.ms | *platform/voidShaping.test.ms | *platform/voidField.test.ms | *platform/voidActivity.test.ms | *platform/voidString.test.ms | *platform/voidSwitch.test.ms | *platform/voidPark.test.ms | *platform/voidWoken.test.ms | *platform/voidFont.test.ms | *platform/canvasFont.test.ms | *platform/voidPaint.test.ms | *platform/windowHost.test.ms | *platform/voidCursor.test.ms | *platform/sokolInput.test.ms | *platform/ionAudio.test.ms | *platform/ionSystemFace.test.ms | *platform/ionCursor.test.ms | *platform/ionAppServices.test.ms | *platform/native[A-Z]*.test.ms | *platform/raiserBridge.test.ms | *platform/raiserLayoutRefusal.test.ms | *platform/raiserImage.test.ms | *platform/raiserClock.test.ms | *platform/raiserFonts.test.ms | *platform/raiser3d.test.ms | *platform/voidRaw.test.ms | *render/scene3d.test.ms | *render/scene3dCamera.test.ms | *render/scene3dNodes.test.ms | *render/scene3dGltf.test.ms | *render/scene2d.test.ms | *render/scene2dPaint.test.ms | *render/scene2dText.test.ms | *render/scene2dBackground.test.ms | *render/scene2dFont.test.ms | *render/scene2dOrder.test.ms | *render/scene2dEffects.test.ms | *render/scene2dGraphics.test.ms | *render/scene2dGraphicsPaint.test.ms | *render/scene2dQuery.test.ms | *render/scene2dTile.test.ms | *platform/voidRawPlacement.test.ms | *platform/voidDevScopeKeys.test.ms | *platform/voidLayerOrder.test.ms | *render/scene2dAnimation.test.ms | *render/scene3dArea.test.ms | *render/scene2dIcon.test.ms | *render/scene3dLayers.test.ms | *render/scene3dOutline.test.ms | *render/scene2dCursorClock.test.ms | *render/scene2dLabelStyle.test.ms | *render/scene3dLightBindings.test.ms | *render/scene3dPointer.test.ms | *render/scene3dOrbit.test.ms | *render/scene3dView.test.ms | *platform/voidRetain.test.ms | *platform/voidPointer.test.ms | *platform/voidPointerLock.test.ms | *render/scene3dPointerLock.test.ms | *platform/voidPressFocus.test.ms | *platform/voidDrop.test.ms | *render/scene2dEvents.test.ms | *render/scene2dGraphicsTexture.test.ms | *render/scene3dAnimation.test.ms | *render/scene3dClip.test.ms | *render/scene3dClipMorph.test.ms | *render/scene3dClipPointer.test.ms | *render/scene3dGltfAssets.test.ms | *render/scene3dHost.test.ms | *render/scene3dDetailed.test.ms | *render/scene3dLook.test.ms | *render/scene3dMaterialBindings.test.ms | *render/scene3dParticles.test.ms | *render/scene3dSkin.test.ms | *render/scene3dLabel.test.ms | *platform/voidActivation.test.ms | *render/scene3dMaterial.test.ms | *render/scene3dCenter.test.ms | *render/scene3dGltfAsync.test.ms | *render/scene3dGltfPointer.test.ms | *render/scene3dPointerMove.test.ms | *render/scene3dMaterialColor.test.ms | *render/scene3dMaterialMoving.test.ms | *render/scene3dSpotLight.test.ms | *render/scene3dShadows.test.ms | *render/scene3dRenderTexture.test.ms | *render/scene3dDecal.test.ms | *render/scene3dLine.test.ms | *render/scene3dAssets.test.ms | *render/assetHolder.test.ms | *render/scene3dPrecompile.test.ms | *render/scene3dStill.test.ms | *platform/sokolCanvas.test.ms | *platform/voidClip.test.ms | *platform/voidDevScope.test.ms | *platform/voidDevScopeScroll.test.ms | *platform/voidDevScopeCapture.test.ms | *platform/voidDevScopeHit.test.ms | *platform/voidDevScopePointer.test.ms | *platform/voidTextSize.test.ms | *platform/voidTransform.test.ms | *platform/voidViewOver3D.test.ms | *platform/voidWheelScroll.test.ms | *platform/voidImage.test.ms | *platform/desktopBack.test.ms | *motion/neonVoid.test.ms | *platform/voidGrid.test.ms | *platform/voidStackFade.test.ms | *platform/voidSvg.test.ms | *platform/voidGradient.test.ms | *platform/voidFontFaces.test.ms | *render/scene3dBorrow.test.ms | *render/scene3dGltfEdit.test.ms | *render/scene3dDescribedMaterial.test.ms | *platform/raiserGridRefusal.test.ms | *platform/raiserRefreshArea.test.ms | *animation/nativeClock.test.ms | *platform/ionStorage.test.ms | *platform/windowsLayerCurve.test.ms | *api/sound.test.ms)
		echo "== js skip $f"
		continue
		;;
	esac
	echo "== js $f"
	"$MSC" test --target=js "$f" --tests-in-dir || fail=1
done
[ $lanes = 1 ] || exit $fail
case "$(uname -s)" in
MINGW* | MSYS* | CYGWIN*)
	if lane windows; then
	echo "== windows image producer ownership"
	bash tests/platform/windowsImageDecode.sh || fail=1
	echo "== windows image consumer lifecycle and drawing"
	bash tests/platform/windowsImageConsumer.sh || fail=1
	echo "== windows gradients drawn in memory"
	{ "$MSC" build tests/platform/windowsGradient.ms --output=out/windowsGradient.exe && out/windowsGradient.exe; } || fail=1
	echo "== windows image real-loop app build (console run is separate)"
	"$MSC" build tests/platform/windowsImageLoop.ms --passC=-DNEON_IMAGE_WORKER_TEST --output=out/windows-image-loop.exe || fail=1
	echo "== windows modal frame-target builds (console run is separate)"
	"$MSC" build tests/platform/windowsModalFrame.ms --output=out/windows-modal-fade.exe || fail=1
	"$MSC" build -d:modalSlide tests/platform/windowsModalFrame.ms --output=out/windows-modal-slide.exe || fail=1
	echo "== desktop examples/voidWindow.ms"
	"$MSC" build examples/voidWindow.ms --output=out/voidWindow.exe || fail=1
	echo "== desktop examples/voidDraw.ms"
	"$MSC" build examples/voidDraw.ms --output=out/voidDraw.exe || fail=1
	echo "== desktop examples/voidInputs.ms"
	"$MSC" build examples/voidInputs.ms --output=out/voidInputs.exe || fail=1
	echo "== desktop examples/voidCanvas.ms"
	"$MSC" build examples/voidCanvas.ms --output=out/voidCanvas.exe || fail=1
	echo "== desktop examples/desktopAudio.ms"
	"$MSC" build examples/desktopAudio.ms --output=out/desktopAudio.exe || fail=1
	echo "== desktop examples/windowsNative/app.ms"
	"$MSC" build examples/windowsNative/app.ms --output=out/windowsNative.exe || fail=1
	echo "== desktop examples/windowsNative/text.ms"
	"$MSC" build examples/windowsNative/text.ms --output=out/windowsText.exe || fail=1
	echo "== desktop examples/windowsNative/ion.ms"
	"$MSC" build examples/windowsNative/ion.ms --output=out/windowsIon.exe || fail=1
	echo "== desktop examples/windowsNative/ionText.ms"
	"$MSC" build examples/windowsNative/ionText.ms --output=out/windowsIonText.exe || fail=1
	echo "== desktop examples/windowsNative/ionPress.ms"
	"$MSC" build examples/windowsNative/ionPress.ms --output=out/windowsIonPress.exe || fail=1
	fi
	;;
Darwin) echo "== desktop skip the macOS window and GPU programs: they run in tests/darwin.sh, on a Mac host of their own" ;;
*) echo "== desktop skip examples/voidWindow.ms, examples/voidDraw.ms, examples/voidInputs.ms, examples/voidCanvas.ms, examples/desktopAudio.ms and examples/windowsNative: Windows-only" ;;
esac
if lane terminal; then
	echo "== terminal pty (pty on POSIX, ConPTY on Windows; needs python3; tmux optional)"
	bash tests/terminal/run.sh || fail=1
fi
if lane ssrParity; then sh tests/ssrParity/run.sh || fail=1; fi
if lane browser; then tests/browser/run.sh ${GATE_BROWSER:-} || fail=1; fi
if lane edge; then sh tests/edge/run.sh || fail=1; fi
exit $fail
