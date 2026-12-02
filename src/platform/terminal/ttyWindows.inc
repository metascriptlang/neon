// The Windows console under tty.h's API. It follows termwiz's Windows terminal
// (~/projects/wezterm/termwiz/src/terminal/windows.rs): `new_with` saves the console modes and code pages
// (:549-552) and `Drop` restores them (:485); VT output is
// ENABLE_VIRTUAL_TERMINAL_PROCESSING | DISABLE_NEWLINE_AUTO_RETURN (:564, :631) and VT input is
// ENABLE_VIRTUAL_TERMINAL_INPUT (:636); raw input clears ECHO, LINE and PROCESSED input and adds WINDOW input
// (:654-665); a character that ConPTY packs into an Alt key-up (a non-BMP one, as an Alt-numpad one) is kept,
// which termwiz's decode_key_record (input.rs:668) drops; the size is srWindow (:166-167, :749); keys and resizes come from ReadConsoleInputW (:127-145).
#include <winsock2.h>
#include <windows.h>
#include <stdlib.h>
#include <string.h>

#define RESTORE_MAX 255
#define CONTROL_C_EXIT 0xC000013AUL
#define INPUT_RECORDS 64

static int attached = 0;
static int exitHookInstalled = 0;
static int winsockReady = 0;
static int inputConsole = 0;
static int inputOn = 0;
static HANDLE hIn = INVALID_HANDLE_VALUE;
static HANDLE hOut = INVALID_HANDLE_VALUE;
static DWORD savedInMode = 0;
static DWORD savedOutMode = 0;
static UINT savedInCP = 0;
static UINT savedOutCP = 0;
static char restoreBytes[RESTORE_MAX + 1];
static size_t restoreLength = 0;
static SOCKET resizeRead = INVALID_SOCKET;
static SOCKET resizeWrite = INVALID_SOCKET;
static SOCKET keyRead = INVALID_SOCKET;
static SOCKET keyWrite = INVALID_SOCKET;
static HANDLE stopEvent = NULL;
static HANDLE reader = NULL;

static int makePair(SOCKET* readEnd, SOCKET* writeEnd) {
	if (!winsockReady) {
		WSADATA data;
		if (WSAStartup(MAKEWORD(2, 2), &data) != 0) return -1;
		winsockReady = 1;
	}
	SOCKET listener = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
	if (listener == INVALID_SOCKET) return -1;
	struct sockaddr_in address;
	memset(&address, 0, sizeof(address));
	address.sin_family = AF_INET;
	address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	int length = (int)sizeof(address);
	SOCKET client = INVALID_SOCKET;
	SOCKET server = INVALID_SOCKET;
	if (bind(listener, (struct sockaddr*)&address, sizeof(address)) != 0 || listen(listener, 1) != 0
		|| getsockname(listener, (struct sockaddr*)&address, &length) != 0) goto failed;
	client = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
	if (client == INVALID_SOCKET || connect(client, (struct sockaddr*)&address, sizeof(address)) != 0) goto failed;
	server = accept(listener, NULL, NULL);
	if (server == INVALID_SOCKET) goto failed;
	closesocket(listener);
	BOOL on = TRUE;
	setsockopt(client, IPPROTO_TCP, TCP_NODELAY, (const char*)&on, sizeof(on));
	*readEnd = server;
	*writeEnd = client;
	return 0;
failed:
	if (client != INVALID_SOCKET) closesocket(client);
	if (server != INVALID_SOCKET) closesocket(server);
	closesocket(listener);
	return -1;
}

static void putModes(void) {
	DWORD ignored;
	if (restoreLength > 0) WriteFile(hOut, restoreBytes, (DWORD)restoreLength, &ignored, NULL);
	SetConsoleMode(hOut, savedOutMode);
	SetConsoleOutputCP(savedOutCP);
	if (inputConsole) {
		SetConsoleMode(hIn, savedInMode | ENABLE_EXTENDED_FLAGS);
		SetConsoleCP(savedInCP);
	}
}

static void onExit(void) {
	if (!attached) return;
	attached = 0;
	putModes();
}

static BOOL WINAPI onControl(DWORD type) {
	if (attached) {
		attached = 0;
		putModes();
	}
	return FALSE;
}

int32_t neonTtyIsTerminal(void) {
	DWORD mode;
	HANDLE out = GetStdHandle(STD_OUTPUT_HANDLE);
	return out != INVALID_HANDLE_VALUE && out != NULL && GetConsoleMode(out, &mode) ? 1 : 0;
}

static int readWindow(SHORT* columns, SHORT* rows) {
	CONSOLE_SCREEN_BUFFER_INFO info;
	HANDLE out = GetStdHandle(STD_OUTPUT_HANDLE);
	if (!GetConsoleScreenBufferInfo(out, &info)) return -1;
	*columns = (SHORT)(1 + info.srWindow.Right - info.srWindow.Left);
	*rows = (SHORT)(1 + info.srWindow.Bottom - info.srWindow.Top);
	return 0;
}

int32_t neonTtyColumns(void) {
	SHORT columns, rows;
	return readWindow(&columns, &rows) == 0 ? (int32_t)columns : 0;
}

int32_t neonTtyRows(void) {
	SHORT columns, rows;
	return readWindow(&columns, &rows) == 0 ? (int32_t)rows : 0;
}

int32_t neonTtyResizeFd(void) {
	return (int32_t)resizeRead;
}

int32_t neonTtyAttach(const char* restore) {
	if (attached) return -2;
	if (!neonTtyIsTerminal()) return -1;
	size_t length = strlen(restore);
	if (length > RESTORE_MAX) return -3;
	hOut = GetStdHandle(STD_OUTPUT_HANDLE);
	hIn = GetStdHandle(STD_INPUT_HANDLE);
	if (!GetConsoleMode(hOut, &savedOutMode)) return -5;
	savedOutCP = GetConsoleOutputCP();
	inputConsole = hIn != INVALID_HANDLE_VALUE && hIn != NULL && GetConsoleMode(hIn, &savedInMode) ? 1 : 0;
	savedInCP = inputConsole ? GetConsoleCP() : 0;
	if (!SetConsoleMode(hOut, savedOutMode | ENABLE_PROCESSED_OUTPUT | ENABLE_VIRTUAL_TERMINAL_PROCESSING | DISABLE_NEWLINE_AUTO_RETURN)) return -6;
	if (makePair(&resizeRead, &resizeWrite) != 0) {
		SetConsoleMode(hOut, savedOutMode);
		return -4;
	}
	SetConsoleOutputCP(CP_UTF8);
	if (inputConsole) {
		SetConsoleCP(CP_UTF8);
		SetConsoleMode(hIn, (savedInMode & ~(DWORD)ENABLE_ECHO_INPUT) | ENABLE_EXTENDED_FLAGS | (savedInMode & ENABLE_QUICK_EDIT_MODE));
	}
	memcpy(restoreBytes, restore, length + 1);
	restoreLength = length;
	SetConsoleCtrlHandler(onControl, TRUE);
	if (!exitHookInstalled) {
		exitHookInstalled = 1;
		atexit(onExit);
	}
	attached = 1;
	return 0;
}

static DWORD WINAPI readLoop(LPVOID unused) {
	HANDLE waits[2];
	waits[0] = hIn;
	waits[1] = stopEvent;
	INPUT_RECORD records[INPUT_RECORDS];
	char bytes[INPUT_RECORDS * 4 * 16];
	unsigned high = 0;
	for (;;) {
		if (WaitForMultipleObjects(2, waits, FALSE, INFINITE) != WAIT_OBJECT_0) break;
		DWORD count = 0;
		if (!ReadConsoleInputW(hIn, records, INPUT_RECORDS, &count)) break;
		size_t used = 0;
		for (DWORD i = 0; i < count; i++) {
			if (records[i].EventType == WINDOW_BUFFER_SIZE_EVENT) {
				char one = 1;
				send(resizeWrite, &one, 1, 0);
				continue;
			}
			if (records[i].EventType != KEY_EVENT) continue;
			unsigned unit = records[i].Event.KeyEvent.uChar.UnicodeChar;
			if (!records[i].Event.KeyEvent.bKeyDown && !(records[i].Event.KeyEvent.wVirtualKeyCode == VK_MENU && unit != 0)) continue;
			WORD repeat = records[i].Event.KeyEvent.wRepeatCount;
			if (unit == 0) continue;
			if (repeat < 1) repeat = 1;
			for (WORD r = 0; r < repeat && used + 4 < sizeof(bytes); r++) {
				unsigned cp = unit;
				if (unit >= 0xD800 && unit <= 0xDBFF) { high = unit; break; }
				if (unit >= 0xDC00 && unit <= 0xDFFF) {
					if (high == 0) { cp = 0xFFFD; }
					else { cp = 0x10000 + ((high - 0xD800) << 10) + (unit - 0xDC00); high = 0; }
				}
				if (cp < 0x80) { bytes[used++] = (char)cp; }
				else if (cp < 0x800) { bytes[used++] = (char)(0xC0 | (cp >> 6)); bytes[used++] = (char)(0x80 | (cp & 63)); }
				else if (cp < 0x10000) { bytes[used++] = (char)(0xE0 | (cp >> 12)); bytes[used++] = (char)(0x80 | ((cp >> 6) & 63)); bytes[used++] = (char)(0x80 | (cp & 63)); }
				else { bytes[used++] = (char)(0xF0 | (cp >> 18)); bytes[used++] = (char)(0x80 | ((cp >> 12) & 63)); bytes[used++] = (char)(0x80 | ((cp >> 6) & 63)); bytes[used++] = (char)(0x80 | (cp & 63)); }
			}
		}
		size_t sent = 0;
		while (sent < used) {
			int n = send(keyWrite, bytes + sent, (int)(used - sent), 0);
			if (n <= 0) goto finished;
			sent += (size_t)n;
		}
	}
finished:
	shutdown(keyWrite, SD_SEND);
	return 0;
}

int32_t neonTtyInputStart(void) {
	if (!attached) return -2;
	if (inputOn) return -3;
	if (!inputConsole) return -1;
	if (makePair(&keyRead, &keyWrite) != 0) return -4;
	stopEvent = CreateEventW(NULL, TRUE, FALSE, NULL);
	if (stopEvent == NULL) return -4;
	DWORD raw = (savedInMode & ~(DWORD)(ENABLE_ECHO_INPUT | ENABLE_LINE_INPUT | ENABLE_PROCESSED_INPUT | ENABLE_QUICK_EDIT_MODE))
		| ENABLE_VIRTUAL_TERMINAL_INPUT | ENABLE_WINDOW_INPUT | ENABLE_EXTENDED_FLAGS;
	if (!SetConsoleMode(hIn, raw)) return -5;
	reader = CreateThread(NULL, 0, readLoop, NULL, 0, NULL);
	if (reader == NULL) {
		SetConsoleMode(hIn, savedInMode | ENABLE_EXTENDED_FLAGS);
		return -6;
	}
	inputOn = 1;
	return 0;
}

int32_t neonTtyInputFd(void) {
	return (int32_t)keyRead;
}

void neonTtyInputStop(void) {
	if (!inputOn) return;
	inputOn = 0;
	SetEvent(stopEvent);
	WaitForSingleObject(reader, INFINITE);
	CloseHandle(reader);
	CloseHandle(stopEvent);
	closesocket(keyWrite);
	reader = NULL;
	stopEvent = NULL;
	keyWrite = INVALID_SOCKET;
	if (attached) SetConsoleMode(hIn, savedInMode | ENABLE_EXTENDED_FLAGS);
}

void neonTtyInterrupt(void) {
	if (attached) {
		attached = 0;
		putModes();
	}
	ExitProcess(CONTROL_C_EXIT);
}

void neonTtyDetach(void) {
	neonTtyInputStop();
	if (!attached) return;
	attached = 0;
	SetConsoleCtrlHandler(onControl, FALSE);
	restoreLength = 0;
	putModes();
	SOCKET write_end = resizeWrite;
	resizeWrite = INVALID_SOCKET;
	if (write_end != INVALID_SOCKET) closesocket(write_end);
}
