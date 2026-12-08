#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

void CobbaiHookAppDelegate(id appDelegate,
                           void (^onToken)(NSData *deviceToken),
                           void (^onFailure)(NSError *error));

NS_ASSUME_NONNULL_END
