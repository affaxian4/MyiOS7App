#import "APIClient.h"
#import "KeychainStore.h"

static NSCache *imageCache;

@implementation APIClient

+ (void)initialize
{
	if (self == [APIClient class]) {
		imageCache = [[NSCache alloc] init];
	}
}

+ (NSURL *)URLForPath:(NSString *)path
{
	NSString *base = [[NSUserDefaults standardUserDefaults] stringForKey:@"server_url"];
	if ([base length] == 0) {
		base = @"http://192.168.1.100:5000";
	}
	while ([base hasSuffix:@"/"]) {
		base = [base substringToIndex:[base length] - 1];
	}
	return [NSURL URLWithString:[base stringByAppendingString:path]];
}

+ (NSMutableURLRequest *)requestForPath:(NSString *)path method:(NSString *)method
{
	NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[self URLForPath:path]
														   cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
													   timeoutInterval:45.0];
	[request setHTTPMethod:method];
	[request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
	NSString *token = [KeychainStore stringForKey:@"bridge_token"];
	if ([token length] > 0) {
		[request setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
	}
	return request;
}

+ (void)sendRequest:(NSURLRequest *)request completion:(APICompletion)completion
{
	[NSURLConnection sendAsynchronousRequest:request queue:[NSOperationQueue mainQueue]
						   completionHandler:^(NSURLResponse *response, NSData *data, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, error);
			return;
		}
		NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
		id result = nil;
		NSError *jsonError = nil;
		if ([data length] > 0) {
			result = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:&jsonError];
		}
		if (http.statusCode == 401) {
			[KeychainStore removeValueForKey:@"bridge_token"];
			[[NSNotificationCenter defaultCenter] postNotificationName:@"MyiOS7AuthenticationExpired" object:nil];
		}
		if (http.statusCode < 200 || http.statusCode >= 300) {
			NSString *message = [result isKindOfClass:[NSDictionary class]] ? result[@"error"] : nil;
			NSError *statusError = [NSError errorWithDomain:@"MyiOS7Bridge"
													   code:http.statusCode
												   userInfo:@{NSLocalizedDescriptionKey: message ?: @"The bridge request failed."}];
			if (completion) completion(nil, statusError);
		} else if (jsonError != nil) {
			if (completion) completion(nil, jsonError);
		} else if (completion) {
			completion(result, nil);
		}
	}];
}

+ (void)get:(NSString *)path completion:(APICompletion)completion
{
	[self sendRequest:[self requestForPath:path method:@"GET"] completion:completion];
}

+ (void)post:(NSString *)path parameters:(NSDictionary *)parameters completion:(APICompletion)completion
{
	NSMutableURLRequest *request = [self requestForPath:path method:@"POST"];
	[request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
	NSError *error = nil;
	NSData *body = [NSJSONSerialization dataWithJSONObject:parameters ?: @{} options:0 error:&error];
	if (body == nil) {
		if (completion) completion(nil, error);
		return;
	}
	[request setHTTPBody:body];
	[self sendRequest:request completion:completion];
}

+ (void)uploadImage:(UIImage *)image caption:(NSString *)caption completion:(APICompletion)completion
{
	NSData *imageData = UIImageJPEGRepresentation(image, 0.88);
	if (imageData == nil) {
		if (completion) completion(nil, [NSError errorWithDomain:@"MyiOS7Bridge" code:0
			userInfo:@{NSLocalizedDescriptionKey: @"The selected image could not be encoded."}]);
		return;
	}
	NSString *boundary = [NSString stringWithFormat:@"Boundary-%@", [[NSUUID UUID] UUIDString]];
	NSMutableURLRequest *request = [self requestForPath:@"/api/upload" method:@"POST"];
	[request setValue:[NSString stringWithFormat:@"multipart/form-data; boundary=%@", boundary] forHTTPHeaderField:@"Content-Type"];
	NSMutableData *body = [NSMutableData data];
	[body appendData:[[NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"caption\"\r\n\r\n%@\r\n",
					   boundary, caption ?: @""] dataUsingEncoding:NSUTF8StringEncoding]];
	[body appendData:[[NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"photo\"; filename=\"upload.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n",
					   boundary] dataUsingEncoding:NSUTF8StringEncoding]];
	[body appendData:imageData];
	[body appendData:[[NSString stringWithFormat:@"\r\n--%@--\r\n", boundary] dataUsingEncoding:NSUTF8StringEncoding]];
	[request setHTTPBody:body];
	[self sendRequest:request completion:completion];
}

+ (void)loadImageAtURL:(NSString *)url completion:(void (^)(UIImage *image))completion
{
	UIImage *cached = [imageCache objectForKey:url ?: @""];
	if (cached != nil) {
		if (completion) completion(cached);
		return;
	}
	if ([url length] == 0) {
		if (completion) completion(nil);
		return;
	}
	NSURL *imageURL = [NSURL URLWithString:url];
	if (imageURL == nil) {
		if (completion) completion(nil);
		return;
	}
	[NSURLConnection sendAsynchronousRequest:[NSURLRequest requestWithURL:imageURL cachePolicy:NSURLRequestReturnCacheDataElseLoad timeoutInterval:30.0]
									   queue:[NSOperationQueue mainQueue]
						   completionHandler:^(NSURLResponse *response, NSData *data, NSError *error) {
		UIImage *image = error == nil ? [UIImage imageWithData:data] : nil;
		if (image != nil) [imageCache setObject:image forKey:url];
		if (completion) completion(image);
	}];
}

@end
