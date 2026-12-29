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
void JTConnect(NSArray<NSString *> *roles, JTEvent update, JTDecision decide);
NSUInteger JTBoundCount(void);
id _Nullable JTValue(NSObject * _Nullable receiver, NSString *field);
BOOL JTSettingsLink(NSObject *model);
NSIndexPath * _Nullable JTCommentIndex(NSObject *manager, NSObject *comment);
NSObject * _Nullable JTCommentAtIndex(NSObject *manager, NSIndexPath *index);
UIView * _Nullable JTCommentThumbnail(UIView *panel, NSInteger index);
BOOL JTExpandReplies(UIView *footer);
BOOL JTVoiceSave(NSObject *cell, BOOL execute);
BOOL JTLeaveChat(NSObject *controller);
BOOL JTNextFeedCell(NSObject *controller, NSObject *cell);
BOOL JTFilteredPlayback(NSObject *controller, BOOL play);
BOOL JTReadInboxRow(NSObject *viewModel, NSObject *row);
BOOL JTTabSelection(UIView *bar, UIView *button);
void JTCloseDownloadPanel(NSObject *manager);
void JTBackground(NSObject *receiver);
BOOL JTPlaybackRate(NSObject *receiver, double rate);
BOOL JTSeek(NSObject *receiver, double seconds);
BOOL JTPictureInPicture(NSObject *component, NSObject *post, BOOL launch);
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
