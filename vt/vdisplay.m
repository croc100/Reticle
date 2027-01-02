// Adds a virtual 2x display and keeps it: vdisplay left|above
#import <AppKit/AppKit.h>
@interface CGVirtualDisplayDescriptor : NSObject
@property(copy) NSString *name; @property unsigned int maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property CGSize sizeInMillimeters; @property(strong) dispatch_queue_t queue;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)w height:(unsigned int)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property unsigned int hiDPI; @property(strong) NSArray *modes;
@end
@interface CGVirtualDisplay : NSObject
@property(readonly) CGDirectDisplayID displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@end
int main(int c, char **v) { @autoreleasepool {
  [NSApplication sharedApplication];
  CGVirtualDisplayDescriptor *d = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
  d.name = @"Virtual"; d.maxPixelsWide = 2560; d.maxPixelsHigh = 1600; d.sizeInMillimeters = CGSizeMake(290, 180);
  d.productID = 0x1234; d.vendorID = 0x3456; d.serialNum = 1; d.queue = dispatch_get_main_queue();
  static CGVirtualDisplay *display; display = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
  CGVirtualDisplaySettings *s = [NSClassFromString(@"CGVirtualDisplaySettings") new]; s.hiDPI = 1;
  s.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1280 height:800 refreshRate:60]];
  BOOL ok = display && [display applySettings:s];
  BOOL above = c > 1 && !strcmp(v[1], "above");
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
    CGDisplayConfigRef cfg; CGBeginDisplayConfiguration(&cfg);
    CGConfigureDisplayOrigin(cfg, display.displayID, above ? 100 : -1280, above ? -800 : -120);
    CGError e = CGCompleteDisplayConfiguration(cfg, kCGConfigureForSession);
    CGRect r = CGDisplayBounds(display.displayID);
    printf("vdisplay ok=%d err=%d id=%u bounds=%.0f,%.0f %.0fx%.0f\n", ok, e, display.displayID, r.origin.x, r.origin.y, r.size.width, r.size.height); fflush(stdout);
  });
  [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited]; [NSApp run];
} return 0; }
