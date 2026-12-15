#include <android/log.h>
#include <jni.h>
#include <stdlib.h>

JNIEnv *niAndroidEnv(void);
jobject niAndroidContext(void);
jclass niAndroidClass(const char *name);

static void check(JNIEnv *e, const char *op) {
	if (!(*e)->ExceptionCheck(e)) return;
	(*e)->ExceptionDescribe(e);
	__android_log_print(ANDROID_LOG_FATAL, "Neon", "%s threw", op);
	abort();
}

typedef struct {
	const char *name;
	jclass cls;
	jmethodID init;
} ViewClass;

static jclass s_params;
static jmethodID s_paramsInit;
static jmethodID s_setParams;

// A native widget's view, made as bridge.c's newView makes every view: at the origin with no size until layout places it.
static void *newClassView(ViewClass *view) {
	JNIEnv *e = niAndroidEnv();
	if (!view->cls) {
		view->cls = niAndroidClass(view->name);
		view->init = (*e)->GetMethodID(e, view->cls, "<init>", "(Landroid/content/Context;)V");
		check(e, view->name);
	}
	if (!s_params) {
		jclass local = (*e)->FindClass(e, "android/widget/FrameLayout$LayoutParams");
		check(e, "FrameLayout.LayoutParams");
		s_params = (*e)->NewGlobalRef(e, local);
		(*e)->DeleteLocalRef(e, local);
		s_paramsInit = (*e)->GetMethodID(e, s_params, "<init>", "(II)V");
		jclass viewClass = (*e)->FindClass(e, "android/view/View");
		s_setParams = (*e)->GetMethodID(e, viewClass, "setLayoutParams", "(Landroid/view/ViewGroup$LayoutParams;)V");
		(*e)->DeleteLocalRef(e, viewClass);
		check(e, "View.setLayoutParams");
	}
	jobject local = (*e)->NewObject(e, view->cls, view->init, niAndroidContext());
	check(e, view->name);
	jobject params = (*e)->NewObject(e, s_params, s_paramsInit, 0, 0);
	(*e)->CallVoidMethod(e, local, s_setParams, params);
	check(e, "setLayoutParams");
	(*e)->DeleteLocalRef(e, params);
	jobject global = (*e)->NewGlobalRef(e, local);
	(*e)->DeleteLocalRef(e, local);
	return global;
}

static ViewClass s_toggle = { "dev.metascript.neon.Toggle" };
static ViewClass s_spinner = { "dev.metascript.neon.Spinner" };
static ViewClass s_overlay = { "dev.metascript.neon.Overlay" };
static ViewClass s_web = { "dev.metascript.neon.Web" };
static ViewClass s_movie = { "dev.metascript.neon.Movie" };
static ViewClass s_camera = { "dev.metascript.neon.CameraPreview" };
static ViewClass s_svg = { "dev.metascript.neon.SvgView" };

void *niSwitchCreate(void) { return newClassView(&s_toggle); }
void *niIndicatorCreate(void) { return newClassView(&s_spinner); }
void *niModalCreate(void) { return newClassView(&s_overlay); }
void *niWebViewCreate(void) { return newClassView(&s_web); }
void *niVideoCreate(void) { return newClassView(&s_movie); }
void *niCameraCreate(void) { return newClassView(&s_camera); }
void *niSvgCreate(void) { return newClassView(&s_svg); }
