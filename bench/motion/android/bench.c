#include <android/log.h>
#include <jni.h>
#include <stdio.h>
#include <stdlib.h>

extern void *niJNIEnv(void);

#define MAX_LIVE 4096
static jobject g_live[MAX_LIVE];
static int g_liveKind[MAX_LIVE];
static int g_liveCount;

void benchLog(const char *line) {
	__android_log_write(ANDROID_LOG_INFO, "NeonBench", line);
}

static void fatal(const char *what) {
	__android_log_print(ANDROID_LOG_FATAL, "NeonBench", "%s", what);
	abort();
}

static JNIEnv *env(void) {
	return (JNIEnv *)niJNIEnv();
}

static jclass cls(JNIEnv *e, const char *name) {
	jclass c = (*e)->FindClass(e, name);
	if (!c) fatal(name);
	return c;
}

static jmethodID method(JNIEnv *e, jclass c, const char *name, const char *sig) {
	jmethodID id = (*e)->GetMethodID(e, c, name, sig);
	if (!id) fatal(name);
	return id;
}

static jobject staticProperty(JNIEnv *e, jclass c, const char *name) {
	jfieldID id = (*e)->GetStaticFieldID(e, c, name, "Landroid/util/Property;");
	if (!id) fatal(name);
	return (*e)->GetStaticObjectField(e, c, id);
}

static jfloatArray pair(JNIEnv *e, float from, float to) {
	jfloat values[2] = { from, to };
	jfloatArray array = (*e)->NewFloatArray(e, 2);
	(*e)->SetFloatArrayRegion(e, array, 0, 2, values);
	return array;
}

int benchChildCount(void *view) {
	JNIEnv *e = env();
	jclass group = cls(e, "android/view/ViewGroup");
	jint count = (*e)->CallIntMethod(e, (jobject)view, method(e, group, "getChildCount", "()I"));
	(*e)->DeleteLocalRef(e, group);
	return count;
}

void benchKeepAwake(void *view) {
	JNIEnv *e = env();
	jclass v = cls(e, "android/view/View");
	(*e)->CallVoidMethod(e, (jobject)view, method(e, v, "setKeepScreenOn", "(Z)V"), JNI_TRUE);
	(*e)->DeleteLocalRef(e, v);
}

static float densityOf(JNIEnv *e, jobject view, jclass v) {
	jobject resources = (*e)->CallObjectMethod(e, view, method(e, v, "getResources", "()Landroid/content/res/Resources;"));
	jclass resourcesClass = cls(e, "android/content/res/Resources");
	jobject metrics = (*e)->CallObjectMethod(e, resources, method(e, resourcesClass, "getDisplayMetrics", "()Landroid/util/DisplayMetrics;"));
	jclass metricsClass = (*e)->GetObjectClass(e, metrics);
	jfloat density = (*e)->GetFloatField(e, metrics, (*e)->GetFieldID(e, metricsClass, "density", "F"));
	(*e)->DeleteLocalRef(e, metricsClass);
	(*e)->DeleteLocalRef(e, metrics);
	(*e)->DeleteLocalRef(e, resourcesClass);
	(*e)->DeleteLocalRef(e, resources);
	return density;
}

static void keep(JNIEnv *e, jobject animator, int kind) {
	if (g_liveCount == MAX_LIVE) fatal("too many live animators");
	g_live[g_liveCount] = (*e)->NewGlobalRef(e, animator);
	g_liveKind[g_liveCount++] = kind;
}

// Cancels every animator benchNativeAnimate started, before their views are removed.
void benchNativeStop(void) {
	JNIEnv *e = env();
	jclass animatorClass = cls(e, "android/animation/Animator");
	jclass propertyAnimatorClass = cls(e, "android/view/ViewPropertyAnimator");
	jmethodID cancelAnimator = method(e, animatorClass, "cancel", "()V");
	jmethodID cancelProperty = method(e, propertyAnimatorClass, "cancel", "()V");
	for (int i = 0; i < g_liveCount; i++) {
		(*e)->CallVoidMethod(e, g_live[i], g_liveKind[i] == 1 ? cancelAnimator : cancelProperty);
		(*e)->DeleteGlobalRef(e, g_live[i]);
	}
	g_liveCount = 0;
	(*e)->DeleteLocalRef(e, animatorClass);
	(*e)->DeleteLocalRef(e, propertyAnimatorClass);
}

// Android's own animators on a view Neon created: mode 1 is one ObjectAnimator per property, mode 2 is
// View.animate(). Both run linear from the view's current translationX and alpha to the same end the Neon
// track reaches, for the same duration.
void benchNativeAnimate(void *view, int mode, double durationMs, double travelDp) {
	JNIEnv *e = env();
	jobject target = (jobject)view;
	jclass v = cls(e, "android/view/View");
	jfloat travel = (jfloat)(travelDp * densityOf(e, target, v));
	jclass linearClass = cls(e, "android/view/animation/LinearInterpolator");
	jobject linear = (*e)->NewObject(e, linearClass, method(e, linearClass, "<init>", "()V"));
	if (mode == 1) {
		jclass oa = cls(e, "android/animation/ObjectAnimator");
		jmethodID ofFloat = (*e)->GetStaticMethodID(e, oa, "ofFloat", "(Ljava/lang/Object;Landroid/util/Property;[F)Landroid/animation/ObjectAnimator;");
		jmethodID setDuration = method(e, oa, "setDuration", "(J)Landroid/animation/ObjectAnimator;");
		jmethodID setInterpolator = method(e, oa, "setInterpolator", "(Landroid/animation/TimeInterpolator;)V");
		jmethodID start = method(e, oa, "start", "()V");
		const char *names[2] = { "TRANSLATION_X", "ALPHA" };
		for (int i = 0; i < 2; i++) {
			jobject property = staticProperty(e, v, names[i]);
			jfloatArray range = i == 0 ? pair(e, 0, travel) : pair(e, 1, 0.3f);
			jobject animator = (*e)->CallStaticObjectMethod(e, oa, ofFloat, target, property, range);
			if ((*e)->ExceptionCheck(e) || !animator) fatal("ObjectAnimator.ofFloat");
			(*e)->CallObjectMethod(e, animator, setDuration, (jlong)durationMs);
			(*e)->CallVoidMethod(e, animator, setInterpolator, linear);
			(*e)->CallVoidMethod(e, animator, start);
			if ((*e)->ExceptionCheck(e)) fatal("ObjectAnimator.start");
			keep(e, animator, 1);
			(*e)->DeleteLocalRef(e, animator);
			(*e)->DeleteLocalRef(e, range);
			(*e)->DeleteLocalRef(e, property);
		}
		(*e)->DeleteLocalRef(e, oa);
	} else {
		jclass vpa = cls(e, "android/view/ViewPropertyAnimator");
		jobject animator = (*e)->CallObjectMethod(e, target, method(e, v, "animate", "()Landroid/view/ViewPropertyAnimator;"));
		const char *self = "Landroid/view/ViewPropertyAnimator;";
		char floatSig[64], longSig[64], interpolatorSig[96];
		snprintf(floatSig, sizeof floatSig, "(F)%s", self);
		snprintf(longSig, sizeof longSig, "(J)%s", self);
		snprintf(interpolatorSig, sizeof interpolatorSig, "(Landroid/animation/TimeInterpolator;)%s", self);
		(*e)->CallObjectMethod(e, animator, method(e, vpa, "translationX", floatSig), travel);
		(*e)->CallObjectMethod(e, animator, method(e, vpa, "alpha", floatSig), 0.3f);
		(*e)->CallObjectMethod(e, animator, method(e, vpa, "setDuration", longSig), (jlong)durationMs);
		(*e)->CallObjectMethod(e, animator, method(e, vpa, "setInterpolator", interpolatorSig), linear);
		(*e)->CallVoidMethod(e, animator, method(e, vpa, "start", "()V"));
		if ((*e)->ExceptionCheck(e)) fatal("ViewPropertyAnimator");
		keep(e, animator, 2);
		(*e)->DeleteLocalRef(e, animator);
		(*e)->DeleteLocalRef(e, vpa);
	}
	(*e)->DeleteLocalRef(e, linear);
	(*e)->DeleteLocalRef(e, linearClass);
	(*e)->DeleteLocalRef(e, v);
}
