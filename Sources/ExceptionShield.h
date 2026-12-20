// ExceptionShield.h
// AVFoundation reports some mistakes by raising Objective-C exceptions, which Swift cannot catch.
// This runs a block and returns the exception text instead of letting it kill the app.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs `block`. Returns nil if it finished normally, or a description if it raised an exception.
NSString * _Nullable GuardianCatch(void (NS_NOESCAPE ^block)(void));

NS_ASSUME_NONNULL_END
