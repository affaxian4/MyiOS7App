#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

typedef void (^APICompletion)(id result, NSError *error);

@interface APIClient : NSObject
+ (void)get:(NSString *)path completion:(APICompletion)completion;
+ (void)post:(NSString *)path parameters:(NSDictionary *)parameters completion:(APICompletion)completion;
+ (void)uploadImage:(UIImage *)image caption:(NSString *)caption completion:(APICompletion)completion;
+ (void)loadImageAtURL:(NSString *)url completion:(void (^)(UIImage *image))completion;
@end
