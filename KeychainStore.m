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
	if (value == nil) {
		OSStatus deleteStatus = SecItemDelete((__bridge CFDictionaryRef)[self queryForKey:key]);
		return deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound;
	}
	NSMutableDictionary *query = [self queryForKey:key];
	NSData *data = [value dataUsingEncoding:NSUTF8StringEncoding];
	NSDictionary *attributes = @{(__bridge id)kSecValueData: data};
	OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)attributes);
	if (status == errSecItemNotFound) {
		query[(__bridge id)kSecValueData] = data;
		status = SecItemAdd((__bridge CFDictionaryRef)query, NULL);
	}
	return status == errSecSuccess;
}

+ (void)removeValueForKey:(NSString *)key
{
	NSDictionary *query = [self queryForKey:key];
	SecItemDelete((__bridge CFDictionaryRef)query);
}

+ (void)clearSessionCredentials
{
	[self removeValueForKey:@"bridge_token"];
	[self removeValueForKey:@"instagram_password"];
}

@end
