// Scrolls whatever UIScrollView or NSScrollView the host made and prints what the process spent in each part of rows.ms's timetable.
#include <TargetConditionals.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#define View NSView
#define Scroll NSScrollView
static NSArray<NSView *> *tops(void) { NSMutableArray *all = NSMutableArray.new; for (NSWindow *w in NSApp.windows) if (w.contentView) [all addObject:w.contentView]; return all; }
static CGFloat height(NSScrollView *s) { return s.documentView.frame.size.height; }
static CGFloat offset(NSScrollView *s) { return s.contentView.bounds.origin.y; }
static void moveTo(NSScrollView *s, CGFloat y) { [s.contentView scrollToPoint:NSMakePoint(0, y)]; [s reflectScrolledClipView:s.contentView]; }
#else
#import <UIKit/UIKit.h>
#define View UIView
#define Scroll UIScrollView
static NSArray<UIView *> *tops(void) { NSMutableArray *all = NSMutableArray.new; for (UIScene *s in UIApplication.sharedApplication.connectedScenes) if ([s isKindOfClass:UIWindowScene.class]) [all addObjectsFromArray:((UIWindowScene *)s).windows]; return all; }
static CGFloat height(UIScrollView *s) { return s.contentSize.height; }
static CGFloat offset(UIScrollView *s) { return s.contentOffset.y; }
static void moveTo(UIScrollView *s, CGFloat y) { s.contentOffset = CGPointMake(0, y); }
#endif
#import <QuartzCore/QuartzCore.h>
#include "driver.h"
#include <mach/mach.h>
#include <pthread.h>
#include <sys/resource.h>
#include <sys/sysctl.h>

bool hostsOnly(const char *part) { const char *only = getenv("HOSTS_ONLY"); return strcmp(only ? only : "", part) == 0; }

@interface NeonHostBench : NSObject
@end
@implementation NeonHostBench {
	CFTimeInterval _began, _last, _wall;
	double _main, _all, _did, _gaps[4000], _worst;
	int _part, _count;
	__weak Scroll *_scroll;
	CGFloat _way;
}

static double mainCpu(void) { struct timespec t; clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static double processCpu(void) { struct rusage u; getrusage(RUSAGE_SELF, &u); return u.ru_utime.tv_sec + u.ru_stime.tv_sec + (u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6; }
// The same work costs the same instructions however busy the machine is, unlike its time.
extern int thread_selfcounts(int type, void *counts, size_t size);
static double instructions(void) { uint64_t count[2] = { 0 }; thread_selfcounts(1, count, sizeof count); return (double)count[0]; }
static double footprintMb(void) { task_vm_info_data_t v; mach_msg_type_number_t n = TASK_VM_INFO_COUNT; task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&v, &n); return v.phys_footprint / 1048576.0; }
void hostsMemory(const char *when) { fprintf(stderr, "%s: %.1f MB\n", when, footprintMb()); }
static double sinceLaunch(void) {
	struct kinfo_proc p; size_t n = sizeof p; int name[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid() };
	sysctl(name, 4, &p, &n, NULL, 0);
	struct timeval now; gettimeofday(&now, NULL);
	return (now.tv_sec - p.kp_proc.p_starttime.tv_sec) * 1e3 + (now.tv_usec - p.kp_proc.p_starttime.tv_usec) / 1e3;
}
static Scroll *tallest(View *v) {
	Scroll *best = [v isKindOfClass:Scroll.class] ? (Scroll *)v : nil;
	for (View *c in v.subviews) { Scroll *s = tallest(c); if (s && (!best || height(s) > height(best))) best = s; }
	return best;
}
static int viewsUnder(View *v) { int n = 1; for (View *c in v.subviews) n += viewsUnder(c); return n; }
static int layersUnder(CALayer *l) { int n = 1; for (CALayer *c in l.sublayers) n += layersUnder(c); return n; }

static int up(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }

- (void)tick:(CADisplayLink *)link {
	static const struct { double from, to; const char *name; } parts[] = {
		{ 3, 5, "idle" }, { 5.5, 10.5, "scroll" }, { 11.5, 13.5, "one label a frame" }, { 15.5, 17.5, "100 labels a frame" } };
	const CFTimeInterval now = CACurrentMediaTime();
	if (!_scroll) {
		for (View *top in tops()) { Scroll *s = tallest(top); if (s && height(s) > 1000) _scroll = s; }
		if (!_scroll) return;
		if (_began > 0) return;
		_began = now; _way = getenv("HOSTS_WAY") ? atof(getenv("HOSTS_WAY")) : 5;
		fprintf(stderr, "content on screen %.0f ms after launch, main thread used %.0f ms\n", sinceLaunch(), mainCpu() * 1e3);
	}
	const double at = now - _began;
	if (_last > 0 && _count < 4000 && _wall > 0) _gaps[_count++] = (now - _last) * 1e3;
	_last = now;
	if (hostsOnly("scroll")) [self scroll];
	const BOOL list = hostsOnly("list");
	if (_part == (list ? 2 : 4) || !(hostsOnly("") || list)) return;
	if (_wall == 0 && at >= parts[_part].from) { _wall = now; _main = mainCpu(); _all = processCpu(); _did = instructions(); _count = 0; }
	if (_wall > 0 && at >= parts[_part].to) {
		const double wall = now - _wall;
		const int n = _count;
		qsort(_gaps, (size_t)n, sizeof(double), up);
		fprintf(stderr, "%-20s main %5.1f%%  process %5.1f%%  main %.2f ms/frame  %.2f Minstr/frame  frames %.0f/s  gap p99 %.1f max %.1f  over 25 ms %d  memory %.1f MB\n", parts[_part].name,
			100 * (mainCpu() - _main) / wall, 100 * (processCpu() - _all) / wall, 1e3 * (mainCpu() - _main) / n, (instructions() - _did) / 1e6 / n, n / wall, _gaps[n * 99 / 100], _gaps[n - 1], ({ int k = 0; for (int i = 0; i < n; i++) k += _gaps[i] > 25; k; }), footprintMb());
		if (_part == 0) fprintf(stderr, "views under the scroller %d, layers %d, content %.0f high\n", viewsUnder(_scroll), layersUnder(_scroll.layer), height(_scroll));
		_wall = 0; _part++;
		if (_part == (list ? 2 : 4)) { fprintf(stderr, "end\n"); }
	}
	if (at > 5.2 && at < 10.6) [self scroll];
	else if (at > 10.6 && offset(_scroll) != 0) moveTo(_scroll, 0);
}
- (void)scroll {
	CGFloat y = offset(_scroll) + _way;
	if (y > (hostsOnly("list") ? 1e6 : 3000) || y < 0) { _way = -_way; y += 2 * _way; }
	moveTo(_scroll, y);
}
+ (void)load {
	static NeonHostBench *bench;
	bench = [NeonHostBench new];
	[bench begin];
}
- (void)begin {
#if TARGET_OS_OSX
	View *top = tops().firstObject;
	if (!top.window.visible) { [self performSelector:_cmd withObject:nil afterDelay:0.01]; return; }
	CADisplayLink *link = [top displayLinkWithTarget:self selector:@selector(tick:)];
#else
	CADisplayLink *link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
#endif
	[link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
@end
