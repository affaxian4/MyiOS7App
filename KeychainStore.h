#import <Foundation/Foundation.h>

@interface KeychainStore : NSObject
+ (NSString *)stringForKey:(NSString *)key;
+ (BOOL)setString:(NSString *)value forKey:(NSString *)key;
+ (void)removeValueForKey:(NSString *)key;
+ (void)clearSessionCredentials;
@end
