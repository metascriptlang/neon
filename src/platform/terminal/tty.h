#ifndef NEON_TERMINAL_TTY_H
#define NEON_TERMINAL_TTY_H

#include <stdint.h>

int32_t neonTtyIsTerminal(void);
int32_t neonTtyColumns(void);
int32_t neonTtyRows(void);
int32_t neonTtyAttach(const char* restore);
void neonTtyDetach(void);
int32_t neonTtyResizeFd(void);
int32_t neonTtyInputStart(void);
int32_t neonTtyInputFd(void);
void neonTtyInputStop(void);
void neonTtyInterrupt(void);

#endif
