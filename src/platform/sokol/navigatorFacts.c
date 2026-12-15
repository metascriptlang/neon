#include <emscripten.h>
#include "navigatorFacts.h"

EM_JS_DEPS(neonNavigatorFacts, "$stringToNewUTF8");

EM_JS(char *, neonNavigatorFactsJs, (void), {
	return stringToNewUTF8([navigator.platform || '', String(navigator.maxTouchPoints || 0), navigator.userAgent || ''].join(String.fromCharCode(31)));
});

static char *facts = 0;

const char *neonNavigatorFacts(void) {
	if (!facts) { facts = neonNavigatorFactsJs(); }
	return facts;
}
