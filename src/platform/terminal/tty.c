#include "tty.h"

#ifdef _WIN32
#include "ttyWindows.inc"
#else

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <termios.h>
#include <unistd.h>

#define RESTORE_MAX 255
#define INPUT_CHUNK 256

#ifdef MSG_NOSIGNAL
#define SEND_FLAGS MSG_NOSIGNAL
#else
#define SEND_FLAGS 0
#endif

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
static int inputOn = 0;
static int keyRead = -1;
static int keyWrite = -1;
static int stopRead = -1;
static int stopWrite = -1;
static pthread_t reader;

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

static void* readLoop(void* unused) {
	(void)unused;
	sigset_t blocked;
	sigfillset(&blocked);
	pthread_sigmask(SIG_BLOCK, &blocked, NULL);
	char buffer[INPUT_CHUNK];
	struct pollfd watched[2];
	watched[0].fd = STDIN_FILENO;
	watched[0].events = POLLIN;
	watched[1].fd = stopRead;
	watched[1].events = POLLIN;
	for (;;) {
		watched[0].revents = 0;
		watched[1].revents = 0;
		if (poll(watched, 2, -1) < 0) {
			if (errno == EINTR) continue;
			break;
		}
		if (watched[1].revents != 0) break;
		if (watched[0].revents == 0) continue;
		ssize_t got = read(STDIN_FILENO, buffer, sizeof(buffer));
		if (got < 0 && (errno == EINTR || errno == EAGAIN)) continue;
		if (got <= 0) break;
		ssize_t sent = 0;
		while (sent < got) {
			ssize_t n = send(keyWrite, buffer + sent, (size_t)(got - sent), SEND_FLAGS);
			if (n <= 0) {
				if (n < 0 && errno == EINTR) continue;
				goto finished;
			}
			sent += n;
		}
	}
finished:
	shutdown(keyWrite, SHUT_WR);
	return NULL;
}

int32_t neonTtyInputStart(void) {
	if (!attached) return -2;
	if (inputOn) return -3;
	struct stat in;
	struct stat out;
	if (!isatty(STDIN_FILENO) || fstat(STDIN_FILENO, &in) != 0 || fstat(STDOUT_FILENO, &out) != 0 || in.st_rdev != out.st_rdev) return -1;
	int pair[2];
	if (socketpair(AF_UNIX, SOCK_STREAM, 0, pair) != 0) return -4;
	int stop[2];
	if (pipe(stop) != 0) {
		close(pair[0]);
		close(pair[1]);
		return -4;
	}
	fcntl(pair[0], F_SETFD, FD_CLOEXEC);
	fcntl(pair[1], F_SETFD, FD_CLOEXEC);
	fcntl(stop[0], F_SETFD, FD_CLOEXEC);
	fcntl(stop[1], F_SETFD, FD_CLOEXEC);
#ifdef SO_NOSIGPIPE
	int one = 1;
	setsockopt(pair[1], SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
#endif
	keyRead = pair[0];
	keyWrite = pair[1];
	stopRead = stop[0];
	stopWrite = stop[1];
	struct termios raw = savedTermios;
	raw.c_iflag &= ~(tcflag_t)(BRKINT | ICRNL | INLCR | IGNCR | ISTRIP | INPCK | IXON | PARMRK);
	raw.c_lflag &= ~(tcflag_t)(ECHO | ICANON | ISIG | IEXTEN);
	raw.c_cflag |= CS8;
	raw.c_cc[VMIN] = 1;
	raw.c_cc[VTIME] = 0;
	if (tcsetattr(STDIN_FILENO, TCSADRAIN, &raw) != 0) {
		close(keyRead); close(keyWrite); close(stopRead); close(stopWrite);
		keyRead = keyWrite = stopRead = stopWrite = -1;
		return -5;
	}
	if (pthread_create(&reader, NULL, readLoop, NULL) != 0) {
		tcsetattr(STDIN_FILENO, TCSADRAIN, &savedTermios);
		close(keyRead); close(keyWrite); close(stopRead); close(stopWrite);
		keyRead = keyWrite = stopRead = stopWrite = -1;
		return -6;
	}
	inputOn = 1;
	return 0;
}

int32_t neonTtyInputFd(void) {
	return keyRead;
}

void neonTtyInputStop(void) {
	if (!inputOn) return;
	inputOn = 0;
	char byte = 1;
	ssize_t ignored = write(stopWrite, &byte, 1);
	(void)ignored;
	shutdown(keyWrite, SHUT_RDWR);
	pthread_join(reader, NULL);
	close(keyWrite);
	close(stopRead);
	close(stopWrite);
	keyWrite = stopRead = stopWrite = -1;
	if (attached) tcsetattr(STDIN_FILENO, TCSADRAIN, &savedTermios);
}

void neonTtyInterrupt(void) {
	struct sigaction dfl;
	memset(&dfl, 0, sizeof(dfl));
	dfl.sa_handler = SIG_DFL;
	sigemptyset(&dfl.sa_mask);
	sigaction(SIGINT, &dfl, NULL);
	if (attached) {
		attached = 0;
		restoreNow();
	}
	raise(SIGINT);
}

void neonTtyDetach(void) {
	neonTtyInputStop();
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

#endif
