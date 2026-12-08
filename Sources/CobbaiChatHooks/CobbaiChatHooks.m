#import "CobbaiChatHooks.h"

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#pragma mark - App delegate hooks

static NSMutableSet<NSString *> *CobbaiHookedMethods(void) {
  static NSMutableSet<NSString *> *methods;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    methods = [NSMutableSet set];
  });
  return methods;
}

static BOOL CobbaiClaim(Class cls, SEL selector) {
  NSString *key = [NSString stringWithFormat:@"%@|%@", NSStringFromClass(cls), NSStringFromSelector(selector)];
  @synchronized(CobbaiHookedMethods()) {
    if ([CobbaiHookedMethods() containsObject:key]) {
      return NO;
    }
    [CobbaiHookedMethods() addObject:key];
    return YES;
  }
}

static Class CobbaiClassToHook(id appDelegate, SEL selector) {
  Class cls = object_getClass(appDelegate);
  if (class_getInstanceMethod(cls, selector) != NULL || ![appDelegate respondsToSelector:selector]) {
    return cls;
  }
  id target = [appDelegate forwardingTargetForSelector:selector];
  if (target != nil && target != appDelegate && class_getInstanceMethod(object_getClass(target), selector) != NULL) {
    return object_getClass(target);
  }
#ifdef DEBUG
  NSLog(@"[cobbai][push] %@ forwards %@ in a way the SDK cannot wrap: call Cobbai.setPushDeviceToken(_:) "
        @"from your own method.", NSStringFromClass(cls), NSStringFromSelector(selector));
#endif
  return Nil;
}

static BOOL CobbaiHookDidRegister(Class cls, void (^onToken)(NSData *)) {
  SEL selector = @selector(application:didRegisterForRemoteNotificationsWithDeviceToken:);
  Method method = class_getInstanceMethod(cls, selector);
  IMP original = method ? method_getImplementation(method) : NULL;
  const char *types = method ? method_getTypeEncoding(method) : "v@:@@";

  IMP replacement = imp_implementationWithBlock(^(id receiver, UIApplication *application, NSData *token) {
    if (original) {
      ((void (*)(id, SEL, UIApplication *, NSData *))original)(receiver, selector, application, token);
    }
    onToken(token);
  });

  if (!class_addMethod(cls, selector, replacement, types)) {
    method_setImplementation(method, replacement);
  }
  return original == NULL;
}

static BOOL CobbaiHookDidFailToRegister(Class cls, void (^onFailure)(NSError *)) {
  SEL selector = @selector(application:didFailToRegisterForRemoteNotificationsWithError:);
  Method method = class_getInstanceMethod(cls, selector);
  IMP original = method ? method_getImplementation(method) : NULL;
  const char *types = method ? method_getTypeEncoding(method) : "v@:@@";

  IMP replacement = imp_implementationWithBlock(^(id receiver, UIApplication *application, NSError *error) {
    if (original) {
      ((void (*)(id, SEL, UIApplication *, NSError *))original)(receiver, selector, application, error);
    }
    onFailure(error);
  });

  if (!class_addMethod(cls, selector, replacement, types)) {
    method_setImplementation(method, replacement);
  }
  return original == NULL;
}

void CobbaiHookAppDelegate(id appDelegate, void (^onToken)(NSData *), void (^onFailure)(NSError *)) {
  SEL tokenSelector = @selector(application:didRegisterForRemoteNotificationsWithDeviceToken:);
  SEL failureSelector = @selector(application:didFailToRegisterForRemoteNotificationsWithError:);
  Class tokenClass = CobbaiClassToHook(appDelegate, tokenSelector);
  Class failureClass = CobbaiClassToHook(appDelegate, failureSelector);

  BOOL added = NO;
  if (tokenClass != Nil && CobbaiClaim(tokenClass, tokenSelector)) {
    added = CobbaiHookDidRegister(tokenClass, onToken) || added;
  }
  if (failureClass != Nil && CobbaiClaim(failureClass, failureSelector)) {
    added = CobbaiHookDidFailToRegister(failureClass, onFailure) || added;
  }

  if (added) {
    UIApplication *application = [UIApplication sharedApplication];
    if (application.delegate == appDelegate) {
      id<UIApplicationDelegate> delegate = application.delegate;
      application.delegate = nil;
      application.delegate = delegate;
    }
  }
}

#pragma mark - Install at launch

@interface CobbaiPushLaunchObserver : NSObject
@end

@implementation CobbaiPushLaunchObserver

+ (void)load {
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(cobbai_applicationDidFinishLaunching:)
                                               name:UIApplicationDidFinishLaunchingNotification
                                             object:nil];
}

+ (void)cobbai_applicationDidFinishLaunching:(NSNotification *)notification {
  Class installer = NSClassFromString(@"CobbaiPushAutoInstaller");
  SEL selector = NSSelectorFromString(@"installAtLaunch");
  if ([installer respondsToSelector:selector]) {
    ((void (*)(id, SEL))[installer methodForSelector:selector])(installer, selector);
  }
}

@end
