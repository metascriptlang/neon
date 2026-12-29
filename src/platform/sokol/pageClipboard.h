#ifndef NEON_PAGE_CLIPBOARD_H
#define NEON_PAGE_CLIPBOARD_H

#include <stdint.h>

// Asks the page's clipboard for its text; neonPageClipboardSaid answers with the same number, and `refused` when the
// browser or the person kept it.
void neonReadPageClipboard(int32_t ask);
void neonWritePageClipboard(const char *text);

#endif
