#import <UIKit/UIKit.h>

extern void JerkTokStart(void);

// Called only when a host has linked this library. No extension processes.
__attribute__((constructor))
static void JTLoaded(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([NSBundle.mainBundle.bundleURL.pathExtension isEqualToString:@"app"]) {
            JerkTokStart();
        }
    });
}
