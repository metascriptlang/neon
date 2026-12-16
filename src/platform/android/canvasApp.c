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
