#define JT_SWIFT 1
#import "JerkTok.h"
#import <objc/runtime.h>
#import <string.h>
extern void JerkTokStart(void);
@interface JTContinuation ()
@property (nonatomic, copy) dispatch_block_t action;
@property (nonatomic, weak) UIView *sourceView;
@end
@implementation JTContinuation
- (void)resume { dispatch_block_t call = _action; _action = nil; if (call) call(); }
@end
static void JTChoose(JTDecision decide, NSObject *owner, NSString *role, id argument, dispatch_block_t invoke) {
    JTContinuation *next = [JTContinuation new];
    if ([argument isKindOfClass:UIView.class]) next.sourceView = argument;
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

// A settings block has the distinct @? return type. JTValue intentionally
// excludes it. Inspect presence only, never retain, expose or invoke a block.
BOOL JTSettingsLink(NSObject *model) {
    if (!NSThread.isMainThread || ![model isKindOfClass:NSClassFromString(@"AWESettingItemModel")]) return NO;
    for (NSString *name in @[@"switchChangedBlock",@"chooseBeforeSwitchBlock"]) {
        SEL key = NSSelectorFromString(name);
        Method m = class_getInstanceMethod(object_getClass(model),key);
        if (!m || strcmp(method_getTypeEncoding(m),"@?16@0:8")) return NO;
        @try {
            if (((id(*)(id,SEL))method_getImplementation(m))(model,key) != nil) return NO;
        } @catch (NSException *exception) { return NO; }
    }
    return YES;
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

NSObject *JTCommentAtIndex(NSObject *manager, NSIndexPath *index) {
    if (![manager isKindOfClass:NSClassFromString(@"AWECommentListManager")] ||
        ![index isKindOfClass:NSIndexPath.class] || index.length != 2 || index.row < 0 || index.section < 0) return nil;
    SEL sel = NSSelectorFromString(@"commentAtIndexPath:");
    Method m = class_getInstanceMethod(object_getClass(manager),sel);
    if (!m || strcmp(method_getTypeEncoding(m),"@24@0:8@16")) return nil;
    @try {
        id item = ((id(*)(id,SEL,id))method_getImplementation(m))(manager,sel,index);
        return [item isKindOfClass:NSClassFromString(@"AWECommentModel")] ? item:nil;
    } @catch (NSException *exception) { return nil; }
}

UIView *JTCommentThumbnail(UIView *panel, NSInteger index) {
    if (![panel isKindOfClass:NSClassFromString(@"TikTokCommentImpl.TTKCommentMultiPhotoPanelView")] ||
        index < 0 || index >= 100 || !panel.window) return nil;
    SEL sel = NSSelectorFromString(@"transitionViewAtThumbnailIndex:");
    Method m = class_getInstanceMethod(object_getClass(panel),sel);
    if (!m || strcmp(method_getTypeEncoding(m),"@24@0:8q16")) return nil;
    @try {
        id view = ((id(*)(id,SEL,NSInteger))method_getImplementation(m))(panel,sel,index);
        return [view isKindOfClass:UIView.class] && view != panel && [view isDescendantOfView:panel] ? view:nil;
    } @catch (NSException *exception) { return nil; }
}

BOOL JTExpandReplies(UIView *footer) {
    if (!NSThread.isMainThread || ![footer isKindOfClass:NSClassFromString(@"AWESubCommentFooterView")] ||
        !footer.window || footer.hidden || !footer.userInteractionEnabled ||
        ![JTValue(footer,@"shouldExpandWhenTapped") boolValue] || [JTValue(footer,@"isLoading") boolValue]) return NO;
    UIView *button = JTValue(footer,@"expandView");
    if (![button isKindOfClass:NSClassFromString(@"TTKCommentExpansionView")] ||
        ![button isDescendantOfView:footer] || button.hidden || button.alpha < 0.02) return NO;
    SEL sel = NSSelectorFromString(@"expandButtonTapped:");
    Method m = class_getInstanceMethod(object_getClass(footer),sel);
    if (!m || strcmp(method_getTypeEncoding(m),"v24@0:8@16")) return NO;
    @try {
        ((void(*)(id,SEL,id))method_getImplementation(m))(footer,sel,button);
        return YES;
    } @catch (NSException *exception) { return NO; }
}

// A chat may be embedded in a panel instead of a navigation stack. On an
// explicit Back from the lock screen let its own controller close that panel.
BOOL JTLeaveChat(NSObject *controller) {
    if (!NSThread.isMainThread || ![controller isKindOfClass:UIViewController.class] ||
        ![controller isKindOfClass:NSClassFromString(@"AWEIMMessageBaseViewController")]) return NO;
    UIViewController *chat = (UIViewController *)controller;
    if (!chat.viewIfLoaded.window || chat.isBeingDismissed || chat.isMovingFromParentViewController ||
        chat.presentedViewController) return NO;
    SEL back = NSSelectorFromString(@"requestGoBack");
    Method m = class_getInstanceMethod(object_getClass(chat),back);
    if (!m || strcmp(method_getTypeEncoding(m),"v16@0:8")) return NO;
    @try {
        ((void(*)(id,SEL))method_getImplementation(m))(chat,back);
        return YES;
    } @catch (NSException *exception) { return NO; }
}

BOOL JTVoiceSave(NSObject *cell, BOOL execute) {
    // Surface TikTok's own Save action only when offered on this voice bubble.
    // No access to recordings, message payloads, caches or download services.
    if (!NSThread.isMainThread || ![cell isKindOfClass:NSClassFromString(@"AWEIMVoiceMessageCellView")] ||
        ![(UIView *)cell window] || [(UIView *)cell isHidden]) return NO;
    @try {
        id message = JTValue(cell,@"message");
        id vm = JTValue(cell,@"cellViewModel");
        id context = JTValue(JTValue(cell,@"cellEventHandler"),@"context");
        Class save = NSClassFromString(@"AWEIMMessageStoreMenuItem");
        if (!save || ![message isKindOfClass:NSClassFromString(@"AWEIMMessage")] ||
            ![vm isKindOfClass:NSClassFromString(@"AWEIMVoiceMessageCellViewModel")] ||
            ![context isKindOfClass:NSClassFromString(@"AWEIMChatComponentContext")] ||
            JTValue(vm,@"message") != message) return NO;
        for (NSString *key in @[@"recalled",@"isDisappearingMessage",@"hasMessageExpiredOnServer"]) {
            if (![JTValue(message,key) isEqual:@NO]) return NO;
        }
        id offered = JTValue(vm,@"menuItemsToDisplay");
        if (![offered isKindOfClass:NSArray.class] || [offered indexOfObjectIdenticalTo:save] == NSNotFound) return NO;
        SEL name = NSSelectorFromString(@"menuItemTitle");
        SEL action = NSSelectorFromString(@"performActionWithMessage:context:longPressPointInCell:");
        Method get = class_getClassMethod(save,name);
        Method invoke = class_getClassMethod(save,action);
        if (!get || !invoke || strcmp(method_getTypeEncoding(get),"@16@0:8") ||
            strcmp(method_getTypeEncoding(invoke),"v48@0:8@16@24{CGPoint=dd}32")) return NO;
        NSString *text = ((id(*)(id,SEL))method_getImplementation(get))(save,name);
        if (![text isKindOfClass:NSString.class]) return NO;
        NSString *label = [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
        NSArray *labels = @[@"save",@"save audio",@"save voice message",@"save to files",@"save voice note",
            @"сохранить",@"сохранить аудио",@"сохранить голосовое сообщение",@"сохранить звук",@"сохранить в файлы",@"сохранить в «файлы»"];
        if (![labels containsObject:label]) return NO;
        if (execute) ((void(*)(id,SEL,id,id,CGPoint))method_getImplementation(invoke))(save,action,message,context,CGPointZero);
        return YES;
    } @catch (NSException *exception) { return NO; }
}

BOOL JTFilteredPlayback(NSObject *controller, BOOL play) {
    if (!NSThread.isMainThread ||
        (![controller isKindOfClass:NSClassFromString(@"AWEAwemeBaseViewController")] &&
         ![controller isKindOfClass:NSClassFromString(@"TTKLivePreviewPageBaseViewController")]) ||
        ![(UIViewController *)controller viewIfLoaded].window) return NO;
    id player = JTValue(controller,@"videoController");
    NSNumber *playing = JTValue(player,@"isPlaying");
    if (![playing isKindOfClass:NSNumber.class] || playing.boolValue == play) return NO;
    SEL sel = NSSelectorFromString(play ? @"play":@"pause");
    Method m = class_getInstanceMethod(object_getClass(controller),sel);
    if (!m || strcmp(method_getTypeEncoding(m),"v16@0:8")) return NO;
    @try {
        ((void(*)(id,SEL))method_getImplementation(m))(controller,sel);
        return YES;
    } @catch (NSException *exception) { return NO; }
}

BOOL JTNextFeedCell(NSObject *controller, NSObject *cell) {
    if (!NSThread.isMainThread || ![controller isKindOfClass:NSClassFromString(@"AWENewFeedTableViewController")] ||
        ![cell isKindOfClass:UITableViewCell.class] || ![(UIView *)cell window] ||
        JTValue(controller,@"currentCell") != cell) return NO;
    id service = JTValue(controller,@"tableViewService");
    if (![service isKindOfClass:NSClassFromString(@"TTKFeedTableViewService")] ||
        JTValue(service,@"currentCell") != cell) return NO;
    SEL sel = NSSelectorFromString(@"scrollToNextVideoAnimated:");
    Method m = class_getInstanceMethod(object_getClass(service),sel);
    if (!m || strcmp(method_getTypeEncoding(m),"v20@0:8B16")) return NO;
    @try {
        ((void(*)(id,SEL,BOOL))method_getImplementation(m))(service,sel,NO);
        return YES;
    } @catch (NSException *exception) { return NO; }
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
            if (decide) JTChoose(decide,owner,role,nil,invoke);
            else { invoke(); if (update) update(owner,role); }
        });
    } else if (!strcmp(types,"v24@0:8@16")) {
        adapted = imp_implementationWithBlock(^(NSObject *owner, id argument) {
            if (!NSThread.isMainThread || ![activeRoles containsObject:role]) {
                ((void(*)(id,SEL,id))original)(owner,sel,argument);
                return;
            }
            void (^invoke)(void) = ^{ ((void(*)(id,SEL,id))original)(owner,sel,argument); };
            if (decide) JTChoose(decide,owner,role,argument,invoke);
            else { invoke(); if (update) update(owner,role); }
        });
    } else if (update && !strcmp(types,"v24@0:8q16")) {
        adapted = imp_implementationWithBlock(^(NSObject *owner, NSInteger reason) {
            ((void(*)(id,SEL,NSInteger))original)(owner,sel,reason);
            if (NSThread.isMainThread && [activeRoles containsObject:role]) update(owner,role);
        });
    } else if (update && !strcmp(types,"v32@0:8@16@24")) {
        adapted = imp_implementationWithBlock(^(NSObject *owner, id first, id second) {
            ((void(*)(id,SEL,id,id))original)(owner,sel,first,second);
            if (NSThread.isMainThread && [activeRoles containsObject:role]) update(owner,role);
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
    } else if (update && !strcmp(types,"v40@0:8@16@24q32")) {
        adapted = imp_implementationWithBlock(^(NSObject *owner, id list, id view, NSInteger section) {
            ((void(*)(id,SEL,id,id,NSInteger))original)(owner,sel,list,view,section);
            if (NSThread.isMainThread && [activeRoles containsObject:role] && [view isKindOfClass:UIView.class]) update(view,role);
        });
    } else if (!strcmp(types,"B16@0:8") && [role isEqualToString:@"noShift"]) {
        adapted = imp_implementationWithBlock(^BOOL(NSObject *owner) {
            if (NSThread.isMainThread && [activeRoles containsObject:role]) return NO;
            return ((BOOL(*)(id,SEL))original)(owner,sel);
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

// The built-in settings row and feed save action only observe their own views.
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
    VIEW("AWEFeedViewTemplateCell","containerDidFullyDisplayWithReason:","settledCell");
    VIEW("AWEFeedViewTemplateCell","containerDidEndDisplaying","retireFeedCell");
    VIEW("TTKLivePreviewPageBaseViewController","containerWillDisplay","post");
    VIEW("TTKLivePreviewPageBaseViewController","setModel:","postChanged");
    VIEW("TTKLivePreviewPageBaseViewController","containerDidFullyDisplayWithReason:","settledPost");
    VIEW("TTKLivePreviewPageBaseViewController","prepareForReuse","retire.post");
    VIEW("TTKLivePreviewPageBaseViewController","containerDidEndDisplaying","retire.post");
    VIEW("TTKFeedUserRecommendCardViewController","containerWillDisplay","post");
    VIEW("TTKFeedUserRecommendCardViewController","containerDidFullyDisplayWithReason:","settledPost");
    VIEW("TTKFeedUserRecommendCardViewController","containerDidEndDisplaying","retire.post");
    VIEW("TTKUserRecommendContainerViewController","containerWillDisplay","post");
    VIEW("TTKUserRecommendContainerViewController","containerDidFullyDisplayWithReason:","settledPost");
    VIEW("TTKUserRecommendContainerViewController","containerDidEndDisplaying","retire.post");
    VIEW("AWEAwemeBaseViewController","containerWillDisplay","post");
    VIEW("AWEFeedCellViewController","playerDidReadyForDisplay:","settledPost");
    VIEW("AWEAwemeBaseViewController","containerDidFullyDisplayWithReason:","settledPost");
    VIEW("AWEAwemeBaseViewController","containerDidEndDisplaying","retire.post");
    VIEW("AWEAwemeBaseViewController","setModel:","postChanged");
    VIEW("AWEAwemeDetailBaseViewController","containerWillDisplay","post");
    VIEW("AWEAwemeDetailBaseViewController","setModel:","postChanged");
    VIEW("AWEAwemeDetailCellViewController","containerWillDisplay","post");
    VIEW("AWEAwemeDetailCellViewController","containerDidFullyDisplayWithReason:","settledPost");
    VIEW("AWEAwemeDetailCellViewController","containerDidEndDisplaying","retire.post");
    VIEW("AWEAwemeDetailCellViewController","prepareForReuse","retire.post");
    VIEW("AWEAwemeDetailCellViewController","setModel:","postChanged");
    VIEW("TTKPhotoAlbumFeedCellController","containerWillDisplay","post");
    VIEW("TTKPhotoAlbumFeedCellController","containerDidFullyDisplayWithReason:","settledPost");
    VIEW("TTKPhotoAlbumFeedCellController","containerDidEndDisplaying","retire.post");
    VIEW("TTKPhotoAlbumFeedCellController","prepareForReuse","retire.post");
    VIEW("TTKPhotoAlbumDetailCellController","containerWillDisplay","post");
    VIEW("TTKPhotoAlbumDetailCellController","containerDidFullyDisplayWithReason:","settledPost");
    VIEW("TTKPhotoAlbumDetailCellController","containerDidEndDisplaying","retire.post");
    VIEW("TTKPhotoAlbumDetailCellController","prepareForReuse","retire.post");
    VIEW("TTKPhotoAlbumDetailCellController","setModel:","postChanged");
    VIEW("TTKPlayableCellViewController","containerDidFullyDisplayWithReason:","settledPost");
    VIEW("TTKPlayableCellViewController","containerDidEndDisplaying","retire.post");
    VIEW("TTKUserRecommendContainerViewController","setModel:","postChanged");
    VIEW("AWECommentPanelBaseCell","configWithComment:","commentCell");
    VIEW("AWECommentPanelBaseCell","prepareForReuse","retire.commentCell");
    VIEW("TTKCommentPanelViewController","viewDidAppear:","discussion");
    VIEW("TTKCommentPanelViewController","commentContainerDidAppearOnScreen","discussion");
    VIEW("TTKCommentPanelViewController","viewDidDisappear:","retire.discussion");
    VIEW("TTKCommentPanelViewController","commentContainerDidDisappearOnScreen","retire.discussion");
    VIEW("TTKCommentPhotoDetailContainerViewController","viewDidAppear:","commentPhoto");
    VIEW("TTKCommentPhotoDetailContainerViewController","viewDidDisappear:","retire.commentPhoto");
    VIEW("AWEUserWorkCollectionViewCell","setModel:","cover");
    VIEW("AWEUserWorkCollectionViewCell","prepareForReuse","retire.cover");
    VIEW("AWEIMMessageBaseViewController","setConversation:","chat");
    VIEW("AWEIMMessageBaseViewController","conversationDidUpdate","chat");
    VIEW("AWEIMMessageBaseViewController","viewWillAppear:","chat");
    VIEW("AWEIMMessageBaseViewController","viewDidAppear:","chat");
    VIEW("AWEIMMessageBaseCellView","updateCellViewModel:","message");
    VIEW("AWEIMMessageBaseCellView","willDisplay","message");
    VIEW("AWEIMMessageBaseCellView","didEndDisplaying","retire.message");
    VIEW("AWEIMUserMessageCellView","willDisplay","message");
    VIEW("AWEIMUserMessageCellView","didEndDisplaying","retire.message");
    VIEW("AWEIMUserMessageCellView","prepareForReuse","retire.message");
    VIEW("AWEIMTextMessageCellView","willDisplay","message");
    VIEW("AWEIMTextMessageCellView","didEndDisplaying","retire.message");
    VIEW("AWEIMTextMessageCellView","prepareForReuse","retire.message");
    VIEW("AWEIMVoiceMessageCellView","prepareForReuse","retire.message");
    VIEW("TikTokIMImplSwift.AWEIMRootMessageBaseCell","willDisplay","showMessage");
    VIEW("TikTokIMImplSwift.AWEIMRootMessageBaseCell","didEndDisplaying","endMessage");
    VIEW("AWEIMMessageListViewController","collectionView:willDisplayCell:forItemAtIndexPath:","showMessage");
    VIEW("AWEIMMessageListViewController","collectionView:didEndDisplayingCell:forItemAtIndexPath:","endMessage");
    VIEW("TTKCommentListControllerComponent","tableView:willDisplayCell:forRowAtIndexPath:","showComment");
    VIEW("TTKCommentListControllerComponent","tableView:didEndDisplayingCell:forRowAtIndexPath:","endComment");
    VIEW("TTKCommentListControllerComponent","tableView:willDisplayHeaderView:forSection:","commentSection");
    VIEW("TTKCommentListControllerComponent","tableView:willDisplayFooterView:forSection:","commentSection");
    VIEW("TTKCommentListControllerComponent","tableView:didEndDisplayingFooterView:forSection:","retire.commentSection");
    VIEW("AWEIMMessageBaseCellView","prepareForReuse","retire.message");
    VIEW("AWEIMMessageBaseViewController","viewWillDisappear:","chatHide");
    VIEW("AWESubCommentFooterView","updateExpandButtonHiddenState","replies");
    VIEW("AWESubCommentFooterView","willDisplayWithCommentListManager:mainComment:","replies");
    VIEW("TTKPlayInteractionVideoTransformManager","shouldShrinkInComment","noShift");
    VIEW("TTKAvatar","render","avatar");
    VIEW("TTKAvatar","imageDidLoadWithImage:error:","avatar");
    VIEW("TTKAvatar","didFinishUpdateAwemeUser","avatar");
    VIEW("TTKAvatar","prepareForReuse","retire.avatar");
    VIEW("AWEFeedContainerViewController","viewDidAppear:","header");
    VIEW("TTKStory2FeedCollectionView","beginAnimateScrollToOffset:autoAdvanced:interval:","stories");
    VIEW("TTKFeedXTabContainerViewController","disablePullToRefreshGestureRecognizer","refresh");
    VIEW("AWEFeedContainerViewController","disablePullToRefreshGestureRecognizer","refresh");
    VIEW("AWEFeedRootViewController","disablePullToRefreshGestureRecognizer","refresh");
    VIEW("AWENewFeedTableViewController","disablePullToRefreshGestureRecognizer","refresh");
    VIEW("TTKFeedInteractionPlayerContainerElement","disablePullToRefreshGestureRecognizer","refresh");
    VIEW("TTKMediaVideoPlayerController","play","player");
    VIEW("AWEVideoPlayerController","play","player");
    VIEW("AWEPlayInteractionProgressManager","showProgressSliderWhenWillDisplay","progressSource");
    VIEW("AWEPlayInteractionProgressManager","addProgressViewIfNeed","progressSource");
    VIEW("AWEPlayInteractionProgressManager","containerDidFullyDisplayWithReason:","progressSource");
    VIEW("AWEPlayInteractionProgressManager","containerDidEndDisplaying","progressRetire");
    VIEW("TTKFeedPictureInPictureComponent","containerViewDidAppear","pipSource");
    VIEW("TTKFeedPictureInPictureComponent","playerDidReadyForDisplay:itemInfo:","pipSource");
    VIEW("TTKFeedPictureInPictureComponent","containerViewDidDisappear","pipRetire");
    VIEW("TTKProfileHomeViewController","viewWillAppear:","account");
    VIEW("TTKProfileHomeViewController","viewDidAppear:","account");
    VIEW("TTKProfileHomeViewController","didFinishUpdateAwemeUser","account");
    VIEW("TTKProfileOtherViewController","viewDidAppear:","profile");
    VIEW("TTKProfileOtherViewController","didFinishUpdateAwemeUser","profile");
    VIEW("AWEIMInboxDMSectionController","viewControllerDidAppear:","inbox");
    VIEW("AWEIMInboxDMSectionController","viewControllerDidDisappear:","retire.inbox");
    VIEW("AWEIMChatListCellContainerView","inboxCellDidConfigCell","chatPreview");
    VIEW("AWEIMChatListCellContainerView","inboxCellWillDisplay","chatPreview");
    VIEW("AWEIMChatListCellContainerView","inboxVCWillAppear","chatPreview");
    VIEW("AWEIMChatListCellContainerView","inboxVCDidAppear","chatPreview");
    VIEW("AWEIMChatListCellContainerView","inboxCellDidEndDisplay","retire.chatPreview");
    VIEW("AWEIMChatListCellContainerView","inboxCellPrepareForReuse","retire.chatPreview");
    VIEW("TTKPlayInteractionLikeElement","containerWillDisplay","likes");
    VIEW("TTKPlayInteractionLikeElement","mountStateDidUpdate","likes");
    VIEW("AWEPlayInteractionCommentElement","containerWillDisplay","comments");
    VIEW("AWEPlayInteractionCommentElement","mountStateDidUpdate","comments");
    VIEW("AWEPlayInteractionCommentElement","containerDidEndDisplaying","retire.comments");
    VIEW("AWEPlayInteractionShareElement","containerWillDisplay","shares");
    VIEW("AWEPlayInteractionShareElement","mountStateDidUpdate","shares");
    VIEW("AWEPlayInteractionShareElement","containerDidEndDisplaying","retire.shares");
    VIEW("TTKPlayInteractionFavoriteElement","containerWillDisplay","saves");
    VIEW("TTKPlayInteractionFavoriteElement","mountStateDidUpdate","saves");
    VIEW("TTKTabBar","layoutSubviews","tabs");
    VIEW("TTKTabBarButton","onTapWithSender:","tabTapped");
    VIEW("TTKTabBarButton","onDoubleTapWithSender:","tabTapped");
    ACTION("TTKFeedInteractionLikeManager","onLikeButtonClicked","likeVideo");
    ACTION("TTKFeedInteractionLikeManager","onLikeButtonClickedWithEnterMethod:","likeVideo");
    ACTION("TTKFeedInteractionLikeManager","doubleTapLikeWithAnimation:","double");
    ACTION("TTKFeedInteractionFavoriteManager","favoriteButtonClicked","favorite");
    ACTION("TTKFeedInteractionFavoriteManager","favoriteGuideButtonClicked","favorite");
    ACTION("AWECommentPanelBaseCell","onLikeAction:","likeComment");
    ACTION("TTKCommentPhotoDetailCommentView","onLikeAction:","likeComment");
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
