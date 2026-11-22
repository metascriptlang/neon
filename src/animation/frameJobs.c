#include <stdbool.h>
#include "runtime/promise/dispatch.h"
#include "frameJobs.h"

int32_t neonFrameDrainJobs(void) {
	bool didWork = false;
	msProcessCallbacks(msGetDispatcher(), &didWork);
	return didWork ? 1 : 0;
}
