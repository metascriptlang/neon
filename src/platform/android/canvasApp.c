#include "../../../../void/src/host/androidApp.h"
#include "../native/app.h"
#include <android/log.h>
#include <jni.h>
#include <stdlib.h>
#include <string.h>

JNIEnv *niAndroidEnv(void) { return voidAndroidEnv(); }

jobject niAndroidContext(void) { return voidAndroidActivity(); }

jclass niAndroidClass(const char *name) {
	JNIEnv *e = voidAndroidEnv();
	jobject loader = voidAndroidClassLoader();
	jmethodID loadClass = (*e)->GetMethodID(e, (*e)->GetObjectClass(e, loader), "loadClass",
		"(Ljava/lang/String;)Ljava/lang/Class;");
	jstring jname = (*e)->NewStringUTF(e, name);
	jclass local = (jclass)(*e)->CallObjectMethod(e, loader, loadClass, jname);
	if ((*e)->ExceptionCheck(e)) {
		(*e)->ExceptionDescribe(e);
		__android_log_print(ANDROID_LOG_FATAL, "Neon", "%s did not load in the canvas app", name);
		abort();
	}
	jclass global = (*e)->NewGlobalRef(e, local);
	(*e)->DeleteLocalRef(e, local);
	(*e)->DeleteLocalRef(e, jname);
	return global;
}

void niInvokeClosure(msClosure c) {
	if (!c.fn) return;
	if (c.env) ((void (*)(void *))c.fn)(c.env);
	else ((void (*)(void))c.fn)();
}

static msClosure s_urlHandler;
static char *g_url;

static void intentArrived(JNIEnv *e, jobject intent) {
	jclass intentClass = (*e)->GetObjectClass(e, intent);
	jmethodID getDataString = (*e)->GetMethodID(e, intentClass, "getDataString", "()Ljava/lang/String;");
	jstring data = (jstring)(*e)->CallObjectMethod(e, intent, getDataString);
	(*e)->DeleteLocalRef(e, intentClass);
	if ((*e)->ExceptionCheck(e)) {
		(*e)->ExceptionDescribe(e);
		__android_log_print(ANDROID_LOG_FATAL, "Neon", "Intent.getDataString threw");
		abort();
	}
	if (!data) return;
	const char *utf = (*e)->GetStringUTFChars(e, data, NULL);
	free(g_url);
	g_url = strdup(utf);
	(*e)->ReleaseStringUTFChars(e, data, utf);
	(*e)->DeleteLocalRef(e, data);
	niInvokeClosure(s_urlHandler);
}

void niCanvasWatchUrls(msClosure handler) {
	s_urlHandler = handler;
	voidAndroidSetIntentHandler(intentArrived);
}

const char *niCanvasOpenedUrl(void) {
	return g_url ? g_url : "";
}

int niAppRunEvent(int kind, const char *value);

typedef struct {
	int kind;
	char *value;
} PostedEvent;

static void runPosted(JNIEnv *e, void *arg) {
	PostedEvent *posted = (PostedEvent *)arg;
	const int taken = niAppRunEvent(posted->kind, posted->value);
	if (posted->kind == NI_APP_BACK_PRESS && !taken) {
		jclass app = niAndroidClass("dev.metascript.neon.App");
		jmethodID back = (*e)->GetStaticMethodID(e, app, "backUnhandled", "()V");
		(*e)->CallStaticVoidMethod(e, app, back);
		if ((*e)->ExceptionCheck(e)) {
			(*e)->ExceptionDescribe(e);
			__android_log_print(ANDROID_LOG_FATAL, "Neon", "App.backUnhandled threw");
			abort();
		}
	}
	free(posted->value);
	free(posted);
}

// Java raises app events on the UI thread; the program runs on Void's app thread, so the event waits there in order.
// A back press is consumed at once and goes back to the activity if the program does not take it.
int niAppEventArrived(int kind, const char *value) {
	PostedEvent *posted = (PostedEvent *)malloc(sizeof(PostedEvent));
	posted->kind = kind;
	posted->value = strdup(value);
	voidAndroidPostToApp(runPosted, posted);
	return kind == NI_APP_BACK_PRESS ? 1 : 0;
}
