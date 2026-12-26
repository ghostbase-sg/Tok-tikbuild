// Simulator only. Exercise the exact SDK notification sequence using its own
// offline test API. No provider, OAuth client, accounts, identifiers or tokens.
#import <UIKit/UIKit.h>
#import <GTMSessionFetcher/GTMSessionFetcher.h>
#if !TARGET_OS_SIMULATOR || GTM_DISABLE_FETCHER_TEST_BLOCK
#error Google transport tests require an offline simulator
#endif

void JTCheckGoogleTransport(NSInteger code, BOOL match, BOOL transient, void (^done)(NSInteger)) {
    NSURL *url = [NSURL URLWithString:@"https://fixture.invalid/profile"];
    GTMSessionFetcher *fetcher = [GTMSessionFetcher fetcherWithURL:url];
    fetcher.comment = match ? @"GIDSignIn: fetch basic profile info" : @"unrelated";
    fetcher.retryEnabled = transient;
    fetcher.minRetryInterval = 1;
    fetcher.maxRetryInterval = 3;
    __block NSUInteger attempt = 0;
    fetcher.testBlock = ^(GTMSessionFetcher *sender, GTMSessionFetcherTestResponse respond) {
        NSInteger result = (++attempt == 1 && transient) ? 503 : code;
        NSHTTPURLResponse *http = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:result
                                                           HTTPVersion:@"HTTP/1.1" headerFields:@{}];
        respond(http, [@"{}" dataUsingEncoding:NSUTF8StringEncoding], nil);
    };
    [fetcher beginFetchWithCompletionHandler:^(NSData *data, NSError *error) {
        NSInteger status = (attempt == (transient ? 2 : 1) && (error != nil) == (code >= 400)) ? code : -1;
        dispatch_async(dispatch_get_main_queue(), ^{ done(status); });
    }];
}
