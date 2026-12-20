#import <UIKit/UIKit.h>

@interface CommentsViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
- (id)initWithMediaID:(NSString *)mediaID;
@end
