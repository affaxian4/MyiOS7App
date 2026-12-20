#import "ProfileViewController.h"
#import "APIClient.h"
#import "KeychainStore.h"

@interface ProfileViewController ()
@property (nonatomic, strong) UILabel *profileLabel;
@property (nonatomic, strong) UIButton *retryButton;
@end

@implementation ProfileViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"Profile";
	self.view.backgroundColor = [UIColor whiteColor];
	self.profileLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, 110, self.view.bounds.size.width - 48, 120)];
	self.profileLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	self.profileLabel.textAlignment = NSTextAlignmentCenter;
	self.profileLabel.numberOfLines = 0;
	self.profileLabel.textColor = [UIColor darkGrayColor];
	[self.view addSubview:self.profileLabel];
	self.retryButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.retryButton.frame = CGRectMake(40, 240, self.view.bounds.size.width - 80, 44);
	self.retryButton.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.retryButton setTitle:@"Retry profile" forState:UIControlStateNormal];
	[self.retryButton addTarget:self action:@selector(loadProfile) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.retryButton];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Log Out"
		style:UIBarButtonItemStyleBordered target:self action:@selector(logOut)];
	[self loadProfile];
}

- (void)loadProfile
{
	self.profileLabel.text = @"Loading profile...";
	self.retryButton.enabled = NO;
	[APIClient get:@"/api/v1/profile" completion:^(id result, NSError *error) {
		self.retryButton.enabled = YES;
		if (error != nil) {
			self.profileLabel.text = [APIClient messageForError:error];
			return;
		}
		self.profileLabel.text = [NSString stringWithFormat:@"@%@\nAccount type: %@",
			result[@"username"] ?: @"", result[@"account_type"] ?: @"Unknown"];
	}];
}

- (void)logOut
{
	[APIClient post:@"/api/v1/auth/logout" parameters:@{} completion:^(id result, NSError *error) {
		[KeychainStore clearSessionCredentials];
		[[NSNotificationCenter defaultCenter] postNotificationName:@"NyxogramAuthenticationExpired" object:nil];
		if (error != nil) {
			UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Nyxogram" message:[APIClient messageForError:error]
				delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil];
			[alert show];
		}
	}];
}

@end
