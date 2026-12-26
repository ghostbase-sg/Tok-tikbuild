#ifndef JERKTOK_H
#define JERKTOK_H
#if defined(JT_SWIFT)
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
typedef void (^JTEvent)(NSObject *receiver, NSString *event);
@interface JTContinuation : NSObject
- (void)resume;
@end
typedef void (^JTDecision)(NSObject *receiver, NSString *action, JTContinuation *next);
void JTConnect(JTEvent update, JTDecision decide);
id _Nullable JTValue(NSObject * _Nullable receiver, NSString *field);
NSIndexPath * _Nullable JTCommentIndex(NSObject *manager, NSObject *comment);
void JTSetUIOptions(BOOL freezeRefresh, BOOL stopAdvance, NSArray<NSString *> *roles);
BOOL JTReadInboxRow(NSObject *viewModel, NSObject *row);
void JTBackground(NSObject *receiver);
BOOL JTPlaybackRate(NSObject *receiver, double rate);
NS_ASSUME_NONNULL_END
#else
#ifdef __cplusplus
extern "C" {
#endif
void JerkTokPresent(void);
void JerkTokStart(void);
#ifdef __cplusplus
}
#endif
#endif
#endif
