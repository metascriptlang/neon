#include <android/log.h>
#include <jni.h>
#include <stdlib.h>

void androidConformanceLog(const char *line) {
	__android_log_write(ANDROID_LOG_INFO, "NeonConformance", line);
}

static void fatal(const char *what) {
	__android_log_print(ANDROID_LOG_FATAL, "NeonConformance", "%s", what);
	abort();
}

extern void *niJNIEnv(void);

static JNIEnv *env(void) {
	return (JNIEnv *)niJNIEnv();
}

static jmethodID method(JNIEnv *e, const char *cls, const char *name, const char *sig) {
	jclass c = (*e)->FindClass(e, cls);
	if (!c) fatal(cls);
	jmethodID id = (*e)->GetMethodID(e, c, name, sig);
	if (!id) fatal(name);
	(*e)->DeleteLocalRef(e, c);
	return id;
}

static jfloat floatOf(JNIEnv *e, jobject view, const char *name) {
	jfloat value = (*e)->CallFloatMethod(e, view, method(e, "android/view/View", name, "()F"));
	if ((*e)->ExceptionCheck(e)) fatal(name);
	return value;
}

// The platform view's own state: points for translation, degrees for rotation, the drawable's ARGB int for
// the background. Components 0-5 follow LayerComponent, 6 is the background. The density is the view's
// own resources', read where the bridge read it. getColor is API 24, so it is looked up here on first
// use and never at startup.
double niViewPresented(void *view, int component) {
	JNIEnv *e = env();
	jobject v = (jobject)view;
	if (component == 6) {
		jobject drawable = (*e)->CallObjectMethod(e, v, method(e, "android/view/View", "getBackground", "()Landroid/graphics/drawable/Drawable;"));
		jclass gradient = (*e)->FindClass(e, "android/graphics/drawable/GradientDrawable");
		if (!drawable || !gradient || !(*e)->IsInstanceOf(e, drawable, gradient)) fatal("the view has no gradient background");
		jobject colors = (*e)->CallObjectMethod(e, drawable, method(e, "android/graphics/drawable/GradientDrawable", "getColor", "()Landroid/content/res/ColorStateList;"));
		if ((*e)->ExceptionCheck(e) || !colors) fatal("getColor");
		jint argb = (*e)->CallIntMethod(e, colors, method(e, "android/content/res/ColorStateList", "getDefaultColor", "()I"));
		(*e)->DeleteLocalRef(e, colors);
		(*e)->DeleteLocalRef(e, gradient);
		(*e)->DeleteLocalRef(e, drawable);
		return argb;
	}
	if (component == 3 || component == 4) {
		jobject resources = (*e)->CallObjectMethod(e, v, method(e, "android/view/View", "getResources", "()Landroid/content/res/Resources;"));
		jobject metrics = (*e)->CallObjectMethod(e, resources, method(e, "android/content/res/Resources", "getDisplayMetrics", "()Landroid/util/DisplayMetrics;"));
		jclass metricsClass = (*e)->GetObjectClass(e, metrics);
		jfloat density = (*e)->GetFloatField(e, metrics, (*e)->GetFieldID(e, metricsClass, "density", "F"));
		(*e)->DeleteLocalRef(e, metricsClass);
		(*e)->DeleteLocalRef(e, metrics);
		(*e)->DeleteLocalRef(e, resources);
		return floatOf(e, v, component == 3 ? "getTranslationX" : "getTranslationY") / density;
	}
	switch (component) {
	case 0: return floatOf(e, v, "getAlpha");
	case 1: return floatOf(e, v, "getScaleX");
	case 2: return floatOf(e, v, "getScaleY");
	case 5: return floatOf(e, v, "getRotation");
	}
	fatal("no such component");
	return 0;
}
