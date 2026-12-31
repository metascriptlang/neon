#pragma once
#include <stdbool.h>

// Whether the run keeps to this part; "" asks whether it runs them all.
bool hostsOnly(const char *part);
// Prints the memory the process holds now.
void hostsMemory(const char *when);
