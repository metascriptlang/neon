#import "fontFace.h"
#include "../native/bridge.h"

@interface NeonFace : NSObject
@property(nonatomic) int weight;
@property(nonatomic) BOOL italic;
@property(nonatomic, strong) id descriptor;
@end
@implementation NeonFace
@end

static NSMutableDictionary<NSString *, NSMutableArray<NeonFace *> *> *g_faces;

int niRegisterFace(const char *family, int weight, int italic, const uint8_t *file, int32_t length) {
	NSData *data = [NSData dataWithBytes:file length:(NSUInteger)length];
	CTFontDescriptorRef descriptor = CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)data);
	if (!descriptor) return 0;
	NeonFace *face = [NeonFace new];
	face.weight = weight;
	face.italic = italic != 0;
	face.descriptor = (__bridge_transfer id)descriptor;
	if (!g_faces) g_faces = [NSMutableDictionary dictionary];
	NSString *name = @(family);
	if (!g_faces[name]) g_faces[name] = [NSMutableArray array];
	[g_faces[name] addObject:face];
	return 1;
}

CTFontRef neonDeclaredFont(NSString *family, CGFloat size, BOOL bold, BOOL italic) {
	NeonFace *nearest = nil;
	int least = INT_MAX;
	for (NeonFace *face in g_faces[family]) {
		int distance = abs(face.weight - (bold ? 700 : 400)) + (face.italic == italic ? 0 : 1000);
		if (distance < least) {
			least = distance;
			nearest = face;
		}
	}
	return nearest ? CTFontCreateWithFontDescriptor((__bridge CTFontDescriptorRef)nearest.descriptor, size, NULL) : NULL;
}
