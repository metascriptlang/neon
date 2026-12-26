#include <emscripten.h>
#include <stdlib.h>
#include "pageStorage.h"

EM_JS_DEPS(neonPageStorage, "$UTF8ToString,$stringToUTF8,$lengthBytesUTF8");

EM_JS(int, neonStorageAsk, (int op, const char *keyAt, const char *valueAt), {
	const key = UTF8ToString(Number(keyAt));
	let found = null;
	let said;
	try {
		if (op === 0) found = localStorage.getItem(key);
		else if (op === 1) localStorage.setItem(key, UTF8ToString(Number(valueAt)));
		else if (op === 2) localStorage.removeItem(key);
		else if (op === 3) localStorage.clear();
		else if (op === 4) found = String(localStorage.length);
		else found = localStorage.key(Number(key));
		said = found === null ? 'n' : 'v' + found;
	} catch (e) {
		said = 'e' + e.message;
	}
	Module.neonStorageSaid = said;
	return lengthBytesUTF8(said) + 1;
});

EM_JS(void, neonStorageRead, (char *to, int size), {
	stringToUTF8(Module.neonStorageSaid, Number(to), size);
	Module.neonStorageSaid = null;
});

static char *answer = NULL;

// The bytes are C's own: a program whose C never allocates links no malloc for stringToNewUTF8 to call.
const char *neonStorage(int op, const char *key, const char *value) {
	const int size = neonStorageAsk(op, key, value);
	char *grown = realloc(answer, size);
	if (!grown) abort();
	answer = grown;
	neonStorageRead(answer, size);
	return answer;
}
