// Simulator only. Exercise the exact SDK notification sequence using its own
// offline test API. No provider, OAuth client, accounts, identifiers or tokens.
#import <UIKit/UIKit.h>
#import <GTMSessionFetcher/GTMSessionFetcher.h>
#import "OIDAuthorizationRequest.h"
#import "OIDAuthorizationService.h"
#import "OIDError.h"
#import "OIDExternalUserAgentIOS.h"
#import "OIDExternalUserAgentSession.h"
#import "OIDServiceConfiguration.h"
#if !TARGET_OS_SIMULATOR || GTM_DISABLE_FETCHER_TEST_BLOCK
#error Google transport tests require an offline simulator
#endif

// Exercise the SDK's own web session, URL matching and completion. The
// loopback server can only return a denial to this simulator-only app.
static id<OIDExternalUserAgentSession> localSession;
void JTCheckAppAuth(UIViewController *source, NSURL *local, void (^done)(BOOL)) {
    if (localSession || ![local.scheme isEqualToString:@"http"] ||
        ![local.host isEqualToString:@"127.0.0.1"] || !local.port ||
        (![local.path isEqualToString:@"/appauth/first"] && ![local.path isEqualToString:@"/appauth/peer"]) ||
        local.user || local.password || local.query || local.fragment) {
        done(NO);
        return;
    }
    OIDServiceConfiguration *config = [[OIDServiceConfiguration alloc]
        initWithAuthorizationEndpoint:local tokenEndpoint:[local URLByAppendingPathComponent:@"unused"]];
    OIDAuthorizationRequest *request = [[OIDAuthorizationRequest alloc]
        initWithConfiguration:config clientId:@"local-test" scopes:nil
        redirectURL:[NSURL URLWithString:@"sg.ghostbase.jerktokcapture:/oauth2callback"]
        responseType:OIDResponseTypeCode additionalParameters:nil];
    OIDExternalUserAgentIOS *agent = [[OIDExternalUserAgentIOS alloc]
        initWithPresentingViewController:source prefersEphemeralSession:YES];
    localSession = [OIDAuthorizationService presentAuthorizationRequest:request externalUserAgent:agent
        callback:^(OIDAuthorizationResponse *response, NSError *error) {
            BOOL delivered = !response && [error.domain isEqualToString:OIDOAuthAuthorizationErrorDomain] &&
                             error.code == OIDErrorCodeOAuthAuthorizationAccessDenied;
            dispatch_async(dispatch_get_main_queue(), ^{
                localSession = nil;
                fputs(delivered ? "AppAuth fixture denial delivered\n" : "AppAuth fixture unexpected outcome\n", stderr);
                done(delivered);
            });
        }];
}

void JTCheckGoogleTransport(NSInteger code, BOOL match, BOOL transient, NSUInteger delay, void (^done)(NSInteger)) {
    NSURL *url = [NSURL URLWithString:@"https://fixture.invalid/profile"];
    GTMSessionFetcher *fetcher = [GTMSessionFetcher fetcherWithURL:url];
    fetcher.comment = match ? @"GIDSignIn: fetch basic profile info" : @"unrelated";
    fetcher.retryEnabled = transient;
    fetcher.minRetryInterval = 1;
    fetcher.maxRetryInterval = 15;
    __block NSUInteger attempt = 0;
    fetcher.testBlock = ^(GTMSessionFetcher *sender, GTMSessionFetcherTestResponse respond) {
        NSInteger result = (++attempt == 1 && transient) ? 503 : code;
        NSHTTPURLResponse *http = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:result
                                                           HTTPVersion:@"HTTP/1.1" headerFields:@{}];
        // In 3.3.2 the test transport computes retry eligibility from the
        // supplied NSError, separately from the reported HTTP status.
        NSError *retryError = result == 503 ? [NSError errorWithDomain:kGTMSessionFetcherStatusDomain
                                                                code:result userInfo:nil] : nil;
        void (^reply)(void) = ^{
            respond(http, [@"{}" dataUsingEncoding:NSUTF8StringEncoding], retryError);
        };
        if (delay) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_SEC), dispatch_get_main_queue(), reply);
        } else {
            reply();
        }
    };
    [fetcher beginFetchWithCompletionHandler:^(NSData *data, NSError *error) {
        NSInteger status = (attempt == (transient ? 2 : 1) && (error != nil) == (code >= 400)) ? code : -1;
        dispatch_async(dispatch_get_main_queue(), ^{ done(status); });
    }];
}
