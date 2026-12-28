#define JT_SWIFT 1
#import "JerkTok.h"
#import <objc/runtime.h>
#import <string.h>
extern void JerkTokStart(void);
@interface JTContinuation ()
@property (nonatomic, copy) dispatch_block_t action;
@end
@implementation JTContinuation
- (void)resume { dispatch_block_t call = _action; _action = nil; if (call) call(); }
@end
static void JTChoose(JTDecision decide, NSObject *owner, NSString *role, dispatch_block_t invoke) {
    JTContinuation *next = [JTContinuation new];
    next.action = invoke;
    decide(owner,role,next);
}

__attribute__((constructor))
static void JTLoaded(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([NSBundle.mainBundle.bundleURL.pathExtension isEqualToString:@"app"]) JerkTokStart();
    });
}

// Accessors on the currently displayed models only. No key paths, KVC fallback or ivar reads.
id JTValue(NSObject *receiver, NSString *field) {
    if (!receiver || [field containsString:@":"]) return nil;
    SEL key = NSSelectorFromString(field);
    Method m = class_getInstanceMethod(object_getClass(receiver), key);
    if (!m || method_getNumberOfArguments(m) != 2) return nil;
    IMP getter = method_getImplementation(m);
    char type[16] = {0};
    method_getReturnType(m, type, sizeof(type));
    @try {
        if (!strcmp(type, "@")) return ((id(*)(id,SEL))getter)(receiver,key);
        if (!strcmp(type, "B")) return @(((BOOL(*)(id,SEL))getter)(receiver,key));
        if (!strcmp(type, "i")) return @(((int(*)(id,SEL))getter)(receiver,key));
        if (!strcmp(type, "I")) return @(((unsigned int(*)(id,SEL))getter)(receiver,key));
        if (!strcmp(type, "c")) return @(((signed char(*)(id,SEL))getter)(receiver,key));
        if (!strcmp(type, "q")) return @(((long long(*)(id,SEL))getter)(receiver,key));
        if (!strcmp(type, "Q")) return @(((unsigned long long(*)(id,SEL))getter)(receiver,key));
        if (!strcmp(type, "d")) return @(((double(*)(id,SEL))getter)(receiver,key));
        if (!strcmp(type, "f")) return @(((float(*)(id,SEL))getter)(receiver,key));
    } @catch (NSException *exception) { return nil; }
    return nil;
}

NSIndexPath *JTCommentIndex(NSObject *manager, NSObject *comment) {
    if (![manager isKindOfClass:NSClassFromString(@"AWECommentListManager")] || ![comment isKindOfClass:NSClassFromString(@"AWECommentModel")]) return nil;
    SEL key = NSSelectorFromString(@"getIndexPathForComment:");
    Method method = class_getInstanceMethod(object_getClass(manager),key);
    if (!method || strcmp(method_getTypeEncoding(method),"@24@0:8@16")) return nil;
    @try {
        id index = ((id(*)(id,SEL,id))method_getImplementation(method))(manager,key,comment);
        return [index isKindOfClass:NSIndexPath.class] ? index:nil;
    } @catch (NSException *exception) { return nil; }
}

BOOL JTReadInboxRow(NSObject *viewModel, NSObject *row) {
    if (![viewModel isKindOfClass:NSClassFromString(@"AWEIMInboxDMSectionViewModel")] ||
        ![row isKindOfClass:NSClassFromString(@"AWEIMChatModel")]) return NO;
    SEL action = NSSelectorFromString(@"didSelectMarkAsReadForChat:");
    Method m = class_getInstanceMethod(object_getClass(viewModel),action);
    if (!m || strcmp(method_getTypeEncoding(m),"v24@0:8@16")) return NO;
    @try {
        ((void(*)(id,SEL,id))method_getImplementation(m))(viewModel,action,row);
        return YES;
    } @catch (NSException *exception) { return NO; }
}

void JTBackground(NSObject *receiver) {
    if (![receiver isKindOfClass:NSClassFromString(@"TTKMediaVideoPlayerController")]) return;
    SEL s = NSSelectorFromString(@"playInBackground");
    Method m = class_getInstanceMethod(object_getClass(receiver),s);
    @try {
        if (m && !strcmp(method_getTypeEncoding(m),"v16@0:8") && [JTValue(receiver,@"isBackgroundPlayEnabled") boolValue])
            ((void(*)(id,SEL))method_getImplementation(m))(receiver,s);
    } @catch (NSException *exception) {}
}

BOOL JTSeek(NSObject *receiver, double seconds) {
    if (![receiver isKindOfClass:NSClassFromString(@"TTKMediaVideoPlayerController")] ||
        ![JTValue(JTValue(receiver,@"model"),@"progressBarDraggable") boolValue] ||
        !(seconds >= 0 && seconds <= [JTValue(receiver,@"duration") doubleValue])) return NO;
    SEL sel = NSSelectorFromString(@"seekToTime:completion:");
    Method m = class_getInstanceMethod(object_getClass(receiver),sel);
    if (!m || strcmp(method_getTypeEncoding(m),"v32@0:8d16@?24")) return NO;
    @try {
        ((void(*)(id,SEL,double,dispatch_block_t))method_getImplementation(m))(receiver,sel,seconds,^{});
        return YES;
    } @catch (NSException *exception) { return NO; }
}

// Ask the currently visible feed component and its own service. Use their
// existing policy and player context without changing any eligibility flags.
BOOL JTPictureInPicture(NSObject *component, NSObject *post, BOOL launch) {
    if (![component isKindOfClass:NSClassFromString(@"TTKFeedPictureInPictureComponent")] ||
        ![post isKindOfClass:NSClassFromString(@"AWEAwemeModel")] ||
        JTValue(component,@"currentPlayingAweme") != post ||
        ![JTValue(component,@"isSupportPip") boolValue] ||
        ![JTValue(component,@"isCurrentStateCanStartPictureInPicture") boolValue]) return NO;
    NSObject *service = JTValue(component,@"pipService");
    if (![service isKindOfClass:NSClassFromString(@"TTKFeedPictureInPictureManager")] ||
        ![JTValue(service,@"pictureInPictureEnable") boolValue] ||
        [JTValue(service,@"isTrulyInPictureinPicture") boolValue]) return NO;
    SEL can = NSSelectorFromString(@"isSupportPictureInPictureWithVideo:");
    SEL start = NSSelectorFromString(@"startPictureInPicture");
    Method test = class_getInstanceMethod(object_getClass(component),can);
    Method call = class_getInstanceMethod(object_getClass(service),start);
    if (!test || !call || strcmp(method_getTypeEncoding(test),"B24@0:8@16") ||
        strcmp(method_getTypeEncoding(call),"v16@0:8")) return NO;
    @try {
        if (!((BOOL(*)(id,SEL,id))method_getImplementation(test))(component,can,post)) return NO;
        if (launch) ((void(*)(id,SEL))method_getImplementation(call))(service,start);
        return YES;
    } @catch (NSException *exception) { return NO; }
}

BOOL JTPlaybackRate(NSObject *receiver, double rate) {
    if (!receiver || !(rate >= 0.25 && rate <= 3.0)) return NO;
    SEL sel = NSSelectorFromString(@"setPlaybackRate:");
    Method m = class_getInstanceMethod(object_getClass(receiver),sel);
    if (!m) return NO;
    const char *encoding = method_getTypeEncoding(m);
    IMP set = method_getImplementation(m);
    @try {
        if (!strcmp(encoding,"v20@0:8f16")) ((void(*)(id,SEL,float))set)(receiver,sel,(float)rate);
        else if (!strcmp(encoding,"v24@0:8d16")) ((void(*)(id,SEL,double))set)(receiver,sel,rate);
        else return NO;
        return YES;
    } @catch (NSException *exception) { return NO; }
}

static NSSet<NSString *> *activeRoles;
static NSMutableSet<NSValue *> *installed;
NSUInteger JTBoundCount(void) { return installed.count; }

// The dispatch table is deliberately closed. Never replace an inherited UIKit method.
static void JTBind(NSString *name, NSString *method, NSString *role, JTEvent update, JTDecision decide) {
    if (![activeRoles containsObject:role]) return;
    Class cls = NSClassFromString(name);
    if (!cls) return;
    SEL sel = NSSelectorFromString(method);
    Method m = class_getInstanceMethod(cls,sel);
    if (!m || (class_getSuperclass(cls) && class_getInstanceMethod(class_getSuperclass(cls),sel) == m)) return;
    NSValue *key = [NSValue valueWithPointer:m];
    if ([installed containsObject:key]) return;
    const char *types = method_getTypeEncoding(m);
    IMP original = method_getImplementation(m);
    IMP adapted = NULL;
    if (!strcmp(types,"v16@0:8")) {
        adapted = imp_implementationWithBlock(^(NSObject *owner) {
            if (!NSThread.isMainThread || ![activeRoles containsObject:role]) {
                ((void(*)(id,SEL))original)(owner,sel);
                return;
            }
            void (^invoke)(void) = ^{ ((void(*)(id,SEL))original)(owner,sel); };
            if (decide) JTChoose(decide,owner,role,invoke);
            else { invoke(); if (update) update(owner,role); }
        });
    } else if (!strcmp(types,"v24@0:8@16")) {
        adapted = imp_implementationWithBlock(^(NSObject *owner, id argument) {
            if (!NSThread.isMainThread || ![activeRoles containsObject:role]) {
                ((void(*)(id,SEL,id))original)(owner,sel,argument);
                return;
            }
            void (^invoke)(void) = ^{ ((void(*)(id,SEL,id))original)(owner,sel,argument); };
            if (decide) JTChoose(decide,owner,role,invoke);
            else { invoke(); if (update) update(owner,role); }
        });
    } else if (update && !strcmp(types,"v20@0:8B16")) {
        adapted = imp_implementationWithBlock(^(NSObject *owner, BOOL animated) {
            ((void(*)(id,SEL,BOOL))original)(owner,sel,animated);
            if (NSThread.isMainThread && [activeRoles containsObject:role]) update(owner,role);
        });
    }
    if (update && !strcmp(types,"v40@0:8@16@24@32")) {
        adapted = imp_implementationWithBlock(^(NSObject *owner, id list, id cell, id index) {
            ((void(*)(id,SEL,id,id,id))original)(owner,sel,list,cell,index);
            if (NSThread.isMainThread && [activeRoles containsObject:role] && [cell isKindOfClass:UIView.class]) update(cell,role);
        });
    } else if (!strcmp(types,"B16@0:8") && [role isEqualToString:@"refresh"]) {
        adapted = imp_implementationWithBlock(^BOOL(NSObject *owner) {
            return (NSThread.isMainThread && [activeRoles containsObject:role]) || ((BOOL(*)(id,SEL))original)(owner,sel);
        });
    } else if (!strcmp(types,"B16@0:8") && [role isEqualToString:@"player"]) {
        adapted = imp_implementationWithBlock(^BOOL(NSObject *owner) {
            BOOL result = ((BOOL(*)(id,SEL))original)(owner,sel);
            if (NSThread.isMainThread && [activeRoles containsObject:role]) update(owner,role);
            return result;
        });
    } else if (!strcmp(types,"v44@0:8{CGPoint=dd}16B32d36") && [role isEqualToString:@"stories"]) {
        adapted = imp_implementationWithBlock(^(NSObject *owner, CGPoint point, BOOL automatic, double interval) {
            if (automatic && NSThread.isMainThread && [activeRoles containsObject:role]) return;
            ((void(*)(id,SEL,CGPoint,BOOL,double))original)(owner,sel,point,automatic,interval);
        });
    }
    if (adapted) {
        method_setImplementation(m,adapted);
        [installed addObject:key];
    }
}

// Called on the main thread. A clean install touches only the settings controller.
// Installed methods continue to call the host directly when their role is off.
void JTConnect(NSArray<NSString *> *roles, JTEvent update, JTDecision decide) {
    NSSet *requested = [NSSet setWithArray:roles];
    if ([activeRoles isEqualToSet:requested]) return;
    activeRoles = requested;
    if (!installed) installed = [NSMutableSet set];
#define VIEW(c,m,r) JTBind(@c,@m,@r,update,nil)
#define ACTION(c,m,r) JTBind(@c,@m,@r,nil,decide)
    VIEW("TTKSettingsViewController","viewWillAppear:","settings");
    VIEW("TTKSettingsViewController","viewDidAppear:","settings");
    VIEW("TTKSettingsViewController","refreshPage:","settings");
    VIEW("PNSSwitchCell","cellWillAppear","privacy");
    VIEW("PNSSwitchCell","configWithViewModel:","privacy");
    VIEW("TTKPrivacySettingSwitchTableViewCell","configWithModel:","privacy");
    VIEW("AWESettingsCollectionViewCell","setItemModel:","privacy");
    VIEW("TTKSettingsCollectionViewCell","setItemModel:","privacy");
    VIEW("PNSTableViewController","viewDidAppear:","privacyPage");
    VIEW("AWEFeedViewTemplateCell","containerWillDisplay","feedCell");
    VIEW("AWEAwemeBaseViewController","containerWillDisplay","post");
    VIEW("AWEAwemeBaseViewController","containerDidEndDisplaying","retire");
    VIEW("AWEAwemeBaseViewController","setModel:","postChanged");
    VIEW("AWECommentPanelBaseCell","configWithComment:","commentCell");
    VIEW("AWECommentPanelBaseCell","prepareForReuse","retire");
    VIEW("TTKCommentPanelViewController","viewDidAppear:","discussion");
    VIEW("TTKCommentPanelViewController","viewDidDisappear:","retire");
    VIEW("AWEUserWorkCollectionViewCell","setModel:","cover");
    VIEW("AWEUserWorkCollectionViewCell","prepareForReuse","retire");
    VIEW("AWEIMMessageBaseViewController","viewWillAppear:","chat");
    VIEW("AWEIMMessageBaseViewController","viewDidAppear:","chat");
    VIEW("AWEIMMessageBaseCellView","updateCellViewModel:","message");
    VIEW("AWEIMMessageBaseCellView","willDisplay","message");
    VIEW("AWEIMMessageBaseCellView","didEndDisplaying","retire");
    VIEW("AWEIMUserMessageCellView","willDisplay","message");
    VIEW("AWEIMUserMessageCellView","didEndDisplaying","retire");
    VIEW("AWEIMMessageListViewController","collectionView:willDisplayCell:forItemAtIndexPath:","showMessage");
    VIEW("AWEIMMessageListViewController","collectionView:didEndDisplayingCell:forItemAtIndexPath:","endMessage");
    VIEW("TTKCommentListControllerComponent","tableView:willDisplayCell:forRowAtIndexPath:","showComment");
    VIEW("TTKCommentListControllerComponent","tableView:didEndDisplayingCell:forRowAtIndexPath:","endComment");
    VIEW("AWEIMMessageBaseCellView","prepareForReuse","retire");
    VIEW("AWEIMMessageBaseViewController","viewWillDisappear:","chatHide");
    VIEW("AWESubCommentFooterView","updateExpandButtonHiddenState","replies");
    VIEW("TTKAvatar","render","avatar");
    VIEW("TTKAvatar","didFinishUpdateAwemeUser","avatar");
    VIEW("TTKAvatar","prepareForReuse","retire");
    VIEW("AWEFeedContainerViewController","viewDidAppear:","header");
    VIEW("TTKStory2FeedCollectionView","beginAnimateScrollToOffset:autoAdvanced:interval:","stories");
    VIEW("TTKFeedXTabContainerViewController","disablePullToRefreshGestureRecognizer","refresh");
    VIEW("TTKFeedInteractionPlayerContainerElement","disablePullToRefreshGestureRecognizer","refresh");
    VIEW("TTKMediaVideoPlayerController","play","player");
    VIEW("AWEVideoPlayerController","play","player");
    VIEW("TTKFeedPictureInPictureComponent","containerViewDidAppear","pipSource");
    VIEW("TTKFeedPictureInPictureComponent","containerViewDidDisappear","pipRetire");
    VIEW("TTKProfileHomeViewController","viewWillAppear:","account");
    VIEW("TTKProfileHomeViewController","viewDidAppear:","account");
    VIEW("TTKProfileOtherViewController","viewDidAppear:","profile");
    VIEW("AWEIMInboxDMSectionController","viewControllerDidAppear:","inbox");
    VIEW("AWEIMInboxDMSectionController","viewControllerDidDisappear:","retire");
    VIEW("TTKPlayInteractionLikeElement","containerWillDisplay","likes");
    VIEW("TTKPlayInteractionLikeElement","mountStateDidUpdate","likes");
    VIEW("AWEPlayInteractionCommentElement","containerWillDisplay","comments");
    VIEW("AWEPlayInteractionCommentElement","mountStateDidUpdate","comments");
    VIEW("AWEPlayInteractionShareElement","containerWillDisplay","shares");
    VIEW("AWEPlayInteractionShareElement","mountStateDidUpdate","shares");
    VIEW("TTKPlayInteractionFavoriteElement","containerWillDisplay","saves");
    VIEW("TTKPlayInteractionFavoriteElement","mountStateDidUpdate","saves");
    VIEW("TTKTabBar","layoutSubviews","tabs");
    ACTION("TTKFeedInteractionLikeManager","onLikeButtonClicked","likeVideo");
    ACTION("TTKFeedInteractionLikeManager","onLikeButtonClickedWithEnterMethod:","likeVideo");
    ACTION("TTKFeedInteractionLikeManager","doubleTapLikeWithAnimation:","double");
    ACTION("TTKFeedInteractionFavoriteManager","favoriteButtonClicked","favorite");
    ACTION("TTKFeedInteractionFavoriteManager","favoriteGuideButtonClicked","favorite");
    ACTION("AWECommentPanelBaseCell","onLikeAction:","likeComment");
    ACTION("TTKCommentInteractionLikeView","clickLikeButton","likeComment");
    ACTION("TTKRelationButtonViewModel","follow","follow");
    ACTION("TTKRelationButtonViewModel","unfollow","unfollow");
    ACTION("AWEIMProfileRelationView","p_didTapFollowButton","follow");
    ACTION("AWEIMProfileRelationView","p_didTapUnfollowButton","unfollow");
    ACTION("TTKRepostButtonView","repostButtonTapped:","repost");
    ACTION("TikTokUserProfileImpl.RepostButtonComponent","repostButtonAction:","repost");
    ACTION("TTKUpvoteBubbleScrollerViewController","elementDidTapRepost:","repost");
    ACTION("TTKUpvoteBubbleScrollerViewController","elementDidTapQuickRepostButton:","repost");
    ACTION("TikTokCommentImpl.CommentInputSendButtonViewComponent","didTapSendButton","comment");
    ACTION("TTKCommentQuickInputViewController","sendCommentButtonClicked:","comment");
    ACTION("TTKInternalSharePanelExtensionAdapterImpl","didPressSendFromCell:","send");
    ACTION("AWEIMMainPostShareDMViewController","didPressSendFromCell:","send");
    ACTION("TikTokIMImplSwift.SharePostPickerViewController","onSendTapped","send");
#undef ACTION
#undef VIEW
}
