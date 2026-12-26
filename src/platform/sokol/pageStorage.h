#ifndef NEON_PAGE_STORAGE_H
#define NEON_PAGE_STORAGE_H

// One call on the page's localStorage; `op` is pageStorage.ms's Op, and Op.Key takes an index as its key. The answer
// starts with 'v' before a value, 'n' for none and 'e' before the browser's error (a full or blocked store), in a buffer
// that lives until the next call.
const char *neonStorage(int op, const char *key, const char *value);

#endif
