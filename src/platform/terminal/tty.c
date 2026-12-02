#include "tty.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <termios.h>
#include <unistd.h>

#define RESTORE_MAX 255

static int attached = 0;
static int exitHookInstalled = 0;
static struct termios savedTermios;
static char restoreBytes[RESTORE_MAX + 1];
static size_t restoreLength = 0;
static int resizeRead = -1;
static int resizeWrite = -1;
static struct sigaction savedInt;
static struct sigaction savedTerm;
static struct sigaction savedWinch;

static void restoreNow(void) {
	size_t done = 0;
	while (done < restoreLength) {
		ssize_t n = write(STDOUT_FILENO, restoreBytes + done, restoreLength - done);
		if (n <= 0) {
			if (n < 0 && errno == EINTR) continue;
			break;
		}
		done += (size_t)n;
	}
	tcsetattr(STDOUT_FILENO, TCSANOW, &savedTermios);
}

static void onExit(void) {
	if (!attached) return;
	attached = 0;
	restoreNow();
}

static void onFatalSignal(int sig) {
	if (attached) {
		attached = 0;
		restoreNow();
	}
	raise(sig);
}

static void onResizeSignal(int sig) {
	int saved = errno;
	if (resizeWrite >= 0) {
		char byte = 1;
		ssize_t ignored = write(resizeWrite, &byte, 1);
		(void)ignored;
	}
	errno = saved;
}

static int readWinsize(struct winsize* size) {
	return ioctl(STDOUT_FILENO, TIOCGWINSZ, size);
}

int32_t neonTtyIsTerminal(void) {
	return isatty(STDOUT_FILENO) ? 1 : 0;
}

int32_t neonTtyColumns(void) {
	struct winsize size;
	if (readWinsize(&size) != 0) return 0;
	return (int32_t)size.ws_col;
}

int32_t neonTtyRows(void) {
	struct winsize size;
	if (readWinsize(&size) != 0) return 0;
	return (int32_t)size.ws_row;
}

int32_t neonTtyResizeFd(void) {
	return resizeRead;
}

int32_t neonTtyAttach(const char* restore) {
	if (attached) return -2;
	if (!isatty(STDOUT_FILENO)) return -1;
	size_t length = strlen(restore);
	if (length > RESTORE_MAX) return -3;
	int pair[2];
	if (socketpair(AF_UNIX, SOCK_STREAM, 0, pair) != 0) return -4;
	fcntl(pair[0], F_SETFD, FD_CLOEXEC);
	fcntl(pair[1], F_SETFD, FD_CLOEXEC);
	fcntl(pair[1], F_SETFL, fcntl(pair[1], F_GETFL, 0) | O_NONBLOCK);
	if (tcgetattr(STDOUT_FILENO, &savedTermios) != 0) {
		close(pair[0]);
		close(pair[1]);
		return -5;
	}
	struct termios quiet = savedTermios;
	quiet.c_lflag &= ~(tcflag_t)ECHO;
	tcsetattr(STDOUT_FILENO, TCSADRAIN, &quiet);
	memcpy(restoreBytes, restore, length + 1);
	restoreLength = length;
	resizeRead = pair[0];
	resizeWrite = pair[1];
	struct sigaction fatal;
	memset(&fatal, 0, sizeof(fatal));
	fatal.sa_handler = onFatalSignal;
	sigemptyset(&fatal.sa_mask);
	fatal.sa_flags = SA_RESETHAND;
	sigaction(SIGINT, &fatal, &savedInt);
	sigaction(SIGTERM, &fatal, &savedTerm);
	struct sigaction winch;
	memset(&winch, 0, sizeof(winch));
	winch.sa_handler = onResizeSignal;
	sigemptyset(&winch.sa_mask);
	winch.sa_flags = SA_RESTART;
	sigaction(SIGWINCH, &winch, &savedWinch);
	if (!exitHookInstalled) {
		exitHookInstalled = 1;
		atexit(onExit);
	}
	attached = 1;
	return 0;
}

void neonTtyDetach(void) {
	if (!attached) return;
	attached = 0;
	tcsetattr(STDOUT_FILENO, TCSANOW, &savedTermios);
	sigaction(SIGINT, &savedInt, NULL);
	sigaction(SIGTERM, &savedTerm, NULL);
	sigaction(SIGWINCH, &savedWinch, NULL);
	int write_fd = resizeWrite;
	resizeWrite = -1;
	if (write_fd >= 0) close(write_fd);
}
