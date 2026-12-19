#import "KeychainStore.h"
#import <Security/Security.h>

@implementation KeychainStore

+ (NSMutableDictionary *)queryForKey:(NSString *)key
{
	return [@{
		(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
		(__bridge id)kSecAttrService: @"com.affaxian4.myios7app",
		(__bridge id)kSecAttrAccount: key
	} mutableCopy];
}

+ (NSString *)stringForKey:(NSString *)key
{
	NSMutableDictionary *query = [self queryForKey:key];
	query[(__bridge id)kSecReturnData] = (__bridge id)kCFBooleanTrue;
	query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
	CFTypeRef result = NULL;
	OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
	if (status != errSecSuccess || result == NULL) {
		return nil;
	}
	NSData *data = CFBridgingRelease(result);
	return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

+ (BOOL)setString:(NSString *)value forKey:(NSString *)key
{
	[self removeValueForKey:key];
	if (value == nil) {
		return YES;
	}
	NSMutableDictionary *query = [self queryForKey:key];
	query[(__bridge id)kSecValueData] = [value dataUsingEncoding:NSUTF8StringEncoding];
	return SecItemAdd((__bridge CFDictionaryRef)query, NULL) == errSecSuccess;
}

+ (void)removeValueForKey:(NSString *)key
{
	NSDictionary *query = [self queryForKey:key];
	SecItemDelete((__bridge CFDictionaryRef)query);
}

@end
