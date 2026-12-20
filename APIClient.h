#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

extern NSString * const APIClientErrorDomain;
extern NSString * const APIClientErrorHTTPStatusKey;
extern NSString * const APIClientErrorServerCodeKey;
extern NSString * const APIClientErrorRetryableKey;

typedef NS_ENUM(NSInteger, APIClientErrorCode) {
	APIClientErrorUnknown = 1,
	APIClientErrorAuthenticationRequired,
	APIClientErrorAuthenticationChallenge,
	APIClientErrorRateLimited,
	APIClientErrorNetwork,
	APIClientErrorServer,
	APIClientErrorInvalidResponse,
	APIClientErrorMediaUnavailable
};

typedef void (^APICompletion)(id result, NSError *error);
typedef void (^APIImageCompletion)(UIImage *image, NSError *error);

@interface APIClient : NSObject
+ (void)get:(NSString *)path completion:(APICompletion)completion;
+ (void)post:(NSString *)path parameters:(NSDictionary *)parameters completion:(APICompletion)completion;
+ (void)post:(NSString *)path parameters:(NSDictionary *)parameters serverURL:(NSString *)serverURL completion:(APICompletion)completion;
+ (void)uploadImage:(UIImage *)image caption:(NSString *)caption completion:(APICompletion)completion;
+ (void)loadImageAtURL:(NSString *)url completion:(void (^)(UIImage *image))completion;
+ (void)loadImageAtURL:(NSString *)url completionWithError:(APIImageCompletion)completion;
+ (void)setMockResponses:(NSDictionary *)responses;
+ (NSString *)messageForError:(NSError *)error;
@end
