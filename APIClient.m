#import "APIClient.h"
#import "KeychainStore.h"

NSString * const APIClientErrorDomain = @"com.affaxian4.myios7app.api";
NSString * const APIClientErrorHTTPStatusKey = @"httpStatus";
NSString * const APIClientErrorServerCodeKey = @"serverCode";
NSString * const APIClientErrorRetryableKey = @"retryable";

static NSCache *imageCache;
static NSDictionary *mockResponses;

@implementation APIClient

+ (void)initialize
{
	if (self == [APIClient class]) {
		imageCache = [[NSCache alloc] init];
	}
}

+ (void)setMockResponses:(NSDictionary *)responses
{
	@synchronized(self) {
		mockResponses = [responses copy];
	}
}

+ (NSURL *)URLForPath:(NSString *)path serverURL:(NSString *)serverURL
{
	NSString *base = serverURL;
	if ([base length] == 0) {
		base = [[NSUserDefaults standardUserDefaults] stringForKey:@"server_url"];
	}
	if ([base length] == 0) {
		base = @"http://192.168.1.100:5000";
	}
	while ([base hasSuffix:@"/"]) {
		base = [base substringToIndex:[base length] - 1];
	}
	return [NSURL URLWithString:[base stringByAppendingString:path]];
}

+ (NSMutableURLRequest *)requestForPath:(NSString *)path method:(NSString *)method serverURL:(NSString *)serverURL
{
	NSURL *url = [self URLForPath:path serverURL:serverURL];
	if (url == nil || [url.host length] == 0) {
		return nil;
	}
	NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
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

+ (NSError *)errorWithCode:(APIClientErrorCode)code message:(NSString *)message status:(NSInteger)status serverCode:(NSString *)serverCode retryable:(BOOL)retryable underlyingError:(NSError *)underlyingError
{
	NSMutableDictionary *userInfo = [NSMutableDictionary dictionary];
	userInfo[NSLocalizedDescriptionKey] = message ?: @"The request could not be completed.";
	userInfo[APIClientErrorHTTPStatusKey] = @(status);
	userInfo[APIClientErrorRetryableKey] = @(retryable);
	if ([serverCode length] > 0) userInfo[APIClientErrorServerCodeKey] = serverCode;
	if (underlyingError != nil) userInfo[NSUnderlyingErrorKey] = underlyingError;
	return [NSError errorWithDomain:APIClientErrorDomain code:code userInfo:userInfo];
}

+ (NSError *)networkError:(NSError *)error
{
	NSString *message = @"Network or TLS connection failed. Check your connection and bridge URL, then retry.";
	return [self errorWithCode:APIClientErrorNetwork message:message status:0 serverCode:@"network_error" retryable:YES underlyingError:error];
}

+ (NSError *)statusErrorForResponse:(NSHTTPURLResponse *)http result:(id)result
{
	NSInteger status = http.statusCode;
	NSDictionary *errorObject = [result isKindOfClass:[NSDictionary class]] && [result[@"error"] isKindOfClass:[NSDictionary class]]
		? result[@"error"] : nil;
	NSString *serverCode = errorObject[@"code"];
	NSString *message = errorObject[@"message"];
	if ([message length] == 0 && [result isKindOfClass:[NSDictionary class]] && [result[@"error"] isKindOfClass:[NSString class]]) {
		message = result[@"error"];
	}
	BOOL retryable = [errorObject[@"retryable"] boolValue];
	APIClientErrorCode code = APIClientErrorServer;
	if (status == 428 || [serverCode isEqualToString:@"challenge_required"] ||
		[serverCode isEqualToString:@"two_factor_required"]) {
		code = APIClientErrorAuthenticationChallenge;
	} else if ([serverCode isEqualToString:@"authentication_failed"]) {
		code = APIClientErrorUnknown;
	} else if (status == 401 || status == 403 || [serverCode isEqualToString:@"authentication_required"] ||
		[serverCode isEqualToString:@"session_expired"] || [serverCode isEqualToString:@"forbidden_session"]) {
		code = APIClientErrorAuthenticationRequired;
	} else if (status == 429 || [serverCode isEqualToString:@"rate_limited"]) {
		code = APIClientErrorRateLimited;
		retryable = YES;
	} else if (status >= 500) {
		code = APIClientErrorServer;
		retryable = YES;
	}
	if ([message length] == 0) {
		message = code == APIClientErrorAuthenticationChallenge
			? @"Instagram needs an extra verification step. Complete it in the official app, then try again."
			: @"The bridge request failed. Please try again.";
	}
	return [self errorWithCode:code message:message status:status serverCode:serverCode retryable:retryable underlyingError:nil];
}

+ (NSString *)messageForError:(NSError *)error
{
	if (![error.domain isEqualToString:APIClientErrorDomain]) return error.localizedDescription ?: @"The request failed.";
	switch ((APIClientErrorCode)error.code) {
		case APIClientErrorAuthenticationRequired:
			return @"Your bridge session expired. Sign in again.";
		case APIClientErrorAuthenticationChallenge:
			return @"Instagram requires extra verification (such as a 2FA code or checkpoint). Complete verification in the official app, then retry sign-in.";
		case APIClientErrorRateLimited:
			return @"Instagram or the bridge is rate-limiting requests. Wait a little, then retry.";
		case APIClientErrorNetwork:
			return error.localizedDescription;
		case APIClientErrorMediaUnavailable:
			return @"This media could not be loaded. Check your connection and tap retry.";
		case APIClientErrorInvalidResponse:
			return @"The bridge returned an invalid response. Retry, or check that the bridge is up to date.";
		case APIClientErrorServer:
		case APIClientErrorUnknown:
		default:
			return error.localizedDescription ?: @"The bridge request failed. Please retry.";
	}
}

+ (void)sendRequest:(NSURLRequest *)request completion:(APICompletion)completion
{
	if (request == nil) {
		NSError *error = [self errorWithCode:APIClientErrorUnknown message:@"The bridge URL is invalid." status:0 serverCode:@"invalid_url" retryable:NO underlyingError:nil];
		if (completion) completion(nil, error);
		return;
	}
	NSDictionary *responses = nil;
	@synchronized(self) {
		responses = mockResponses;
	}
	id fixture = responses[request.URL.path];
	if (fixture != nil) {
		NSInteger status = 200;
		id result = fixture;
		if ([fixture isKindOfClass:[NSDictionary class]] && fixture[@"_status"] != nil) {
			status = [fixture[@"_status"] integerValue];
			result = fixture[@"_body"] ?: @{};
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			NSHTTPURLResponse *http = [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:nil];
			[self finishResponse:http result:result parseError:nil completion:completion];
		});
		return;
	}
	[NSURLConnection sendAsynchronousRequest:request queue:[NSOperationQueue mainQueue]
						   completionHandler:^(NSURLResponse *response, NSData *data, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, [self networkError:error]);
			return;
		}
		NSError *jsonError = nil;
		id result = nil;
		if ([data length] > 0) {
			result = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:&jsonError];
		}
		[self finishResponse:(NSHTTPURLResponse *)response result:result parseError:jsonError completion:completion];
	}];
}

+ (void)finishResponse:(NSHTTPURLResponse *)http result:(id)result parseError:(NSError *)parseError completion:(APICompletion)completion
{
	NSDictionary *errorObject = [result isKindOfClass:[NSDictionary class]] && [result[@"error"] isKindOfClass:[NSDictionary class]]
		? result[@"error"] : nil;
	NSString *serverCode = errorObject[@"code"];
	BOOL expiredSession = [serverCode isEqualToString:@"authentication_required"] ||
		[serverCode isEqualToString:@"session_expired"] || [serverCode isEqualToString:@"forbidden_session"] ||
		((http.statusCode == 401 || http.statusCode == 403) && ![http.URL.path isEqualToString:@"/api/login"]);
	if (expiredSession) {
		[KeychainStore clearSessionCredentials];
		[[NSNotificationCenter defaultCenter] postNotificationName:@"MyiOS7AuthenticationExpired" object:nil];
	}
	if (http.statusCode < 200 || http.statusCode >= 300) {
		if (completion) completion(nil, [self statusErrorForResponse:http result:result]);
		return;
	}
	if (parseError != nil || (result != nil && ![result isKindOfClass:[NSDictionary class]] && ![result isKindOfClass:[NSArray class]])) {
		NSError *error = [self errorWithCode:APIClientErrorInvalidResponse message:@"The bridge returned invalid JSON." status:http.statusCode serverCode:@"invalid_response" retryable:YES underlyingError:parseError];
		if (completion) completion(nil, error);
		return;
	}
	if (completion) completion(result, nil);
}

+ (void)get:(NSString *)path completion:(APICompletion)completion
{
	[self sendRequest:[self requestForPath:path method:@"GET" serverURL:nil] completion:completion];
}

+ (void)post:(NSString *)path parameters:(NSDictionary *)parameters completion:(APICompletion)completion
{
	[self post:path parameters:parameters serverURL:nil completion:completion];
}

+ (void)post:(NSString *)path parameters:(NSDictionary *)parameters serverURL:(NSString *)serverURL completion:(APICompletion)completion
{
	NSMutableURLRequest *request = [self requestForPath:path method:@"POST" serverURL:serverURL];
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
		NSError *error = [self errorWithCode:APIClientErrorMediaUnavailable message:@"The selected image could not be encoded." status:0 serverCode:@"image_encoding_failed" retryable:NO underlyingError:nil];
		if (completion) completion(nil, error);
		return;
	}
	NSString *boundary = [NSString stringWithFormat:@"Boundary-%@", [[NSUUID UUID] UUIDString]];
	NSMutableURLRequest *request = [self requestForPath:@"/api/upload" method:@"POST" serverURL:nil];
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
	[self loadImageAtURL:url completionWithError:^(UIImage *image, NSError *error) {
		if (completion) completion(image);
	}];
}

+ (void)loadImageAtURL:(NSString *)url completionWithError:(APIImageCompletion)completion
{
	UIImage *cached = [imageCache objectForKey:url ?: @""];
	if (cached != nil) {
		if (completion) completion(cached, nil);
		return;
	}
	if ([url length] == 0) {
		NSError *error = [self errorWithCode:APIClientErrorMediaUnavailable message:@"The image URL is missing." status:0 serverCode:@"missing_media_url" retryable:YES underlyingError:nil];
		if (completion) completion(nil, error);
		return;
	}
	NSURL *imageURL = [NSURL URLWithString:url];
	if (imageURL == nil || [imageURL.host length] == 0) {
		NSError *error = [self errorWithCode:APIClientErrorMediaUnavailable message:@"The image URL is invalid." status:0 serverCode:@"invalid_media_url" retryable:YES underlyingError:nil];
		if (completion) completion(nil, error);
		return;
	}
	[NSURLConnection sendAsynchronousRequest:[NSURLRequest requestWithURL:imageURL cachePolicy:NSURLRequestReturnCacheDataElseLoad timeoutInterval:30.0]
									   queue:[NSOperationQueue mainQueue]
						   completionHandler:^(NSURLResponse *response, NSData *data, NSError *networkError) {
		UIImage *image = networkError == nil ? [UIImage imageWithData:data] : nil;
		if (image != nil) {
			[imageCache setObject:image forKey:url];
			if (completion) completion(image, nil);
		} else if (networkError == nil && [(NSHTTPURLResponse *)response statusCode] >= 400) {
			NSInteger status = [(NSHTTPURLResponse *)response statusCode];
			NSError *error = [self errorWithCode:APIClientErrorMediaUnavailable
				message:@"The media URL expired or is unavailable. Tap retry to refresh it."
				status:status serverCode:@"media_unavailable" retryable:YES underlyingError:nil];
			if (completion) completion(nil, error);
		} else {
			NSError *error = networkError ? [self networkError:networkError] :
				[self errorWithCode:APIClientErrorMediaUnavailable message:@"The image could not be decoded." status:0 serverCode:@"invalid_image" retryable:YES underlyingError:nil];
			if (completion) completion(nil, error);
		}
	}];
}

@end
