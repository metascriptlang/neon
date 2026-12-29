#include <emscripten.h>
#include <stdlib.h>
#include "pageClipboard.h"

extern void neonPageClipboardSaid(int32_t ask, const char *text, int32_t refused);

EM_JS_DEPS(neonPageClipboard, "$UTF8ToString,$stringToUTF8,$lengthBytesUTF8");

EM_JS(void, neonClipboardTake, (char *to, int size), {
	stringToUTF8(Module.neonClipboardText, Number(to), size);
	Module.neonClipboardText = null;
});

// The bytes are C's own: a program whose C never allocates links no malloc for stringToNewUTF8 to call.
EMSCRIPTEN_KEEPALIVE void neonTellClipboard(int ask, int size, int refused) {
	char *text = malloc(size);
	if (!text) abort();
	neonClipboardTake(text, size);
	neonPageClipboardSaid(ask, text, refused);
	free(text);
}

EM_JS(void, neonClipboardAsk, (int ask), {
	const tell = (text, refused) => {
		Module.neonClipboardText = text;
		_neonTellClipboard(ask, lengthBytesUTF8(text) + 1, refused);
	};
	(async () => navigator.clipboard.readText())().then((text) => tell(text, 0), () => tell('', 1));
});

EM_JS(void, neonClipboardWrite, (const char *textAt), {
	const text = UTF8ToString(Number(textAt));
	(async () => navigator.clipboard.writeText(text))().catch(() => {});
});

void neonReadPageClipboard(int32_t ask) { neonClipboardAsk(ask); }
void neonWritePageClipboard(const char *text) { neonClipboardWrite(text); }
