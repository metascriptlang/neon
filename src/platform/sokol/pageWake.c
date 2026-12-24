#include <emscripten.h>
#include <stdint.h>
#include "pageWake.h"

extern void neonPageTapped(void);
extern void neonPageHidden(int32_t hidden);

EMSCRIPTEN_KEEPALIVE void neonTellTapped(void) { neonPageTapped(); }
EMSCRIPTEN_KEEPALIVE void neonTellHidden(int hidden) { neonPageHidden(hidden); }

EM_JS(int, neonWatchPageJs, (void), {
	for (const kind of ['pointerdown', 'pointerup', 'touchend', 'click', 'keydown']) window.addEventListener(kind, () => { _neonTellTapped(); }, true);
	document.addEventListener('visibilitychange', () => { _neonTellHidden(document.visibilityState === 'hidden' ? 1 : 0); });
	return navigator.userActivation && navigator.userActivation.hasBeenActive ? 1 : 0;
});

int neonWatchPage(void) { return neonWatchPageJs(); }
