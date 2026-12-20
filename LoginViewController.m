#import "LoginViewController.h"
#import "KeychainStore.h"
#import "APIClient.h"

@interface LoginViewController ()
@property (nonatomic, strong) UITextField *serverField;
@property (nonatomic, strong) UITextField *tokenField;
@property (nonatomic, strong) UIButton *loginButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *statusLabel;
@end

@implementation LoginViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor whiteColor];
	self.title = @"Sign In";
	CGFloat width = self.view.bounds.size.width - 40.0;
	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 72, width, 34)];
	title.text = @"Nyxogram";
	title.textAlignment = NSTextAlignmentCenter;
	title.font = [UIFont boldSystemFontOfSize:24];
	[self.view addSubview:title];

	UILabel *instructions = [[UILabel alloc] initWithFrame:CGRectMake(24, 112, width - 8, 58)];
	instructions.text = @"Use an official Instagram professional-account access token. Nyxogram never asks for your Instagram password.";
	instructions.font = [UIFont systemFontOfSize:13];
	instructions.textColor = [UIColor darkGrayColor];
	instructions.numberOfLines = 0;
	instructions.textAlignment = NSTextAlignmentCenter;
	[self.view addSubview:instructions];

	self.serverField = [self fieldAtY:180 placeholder:@"Relay URL (https://your-relay.example)" secure:NO];
	self.serverField.text = [[NSUserDefaults standardUserDefaults] stringForKey:@"server_url"] ?: @"";
	self.tokenField = [self fieldAtY:236 placeholder:@"Official Instagram access token" secure:YES];
	self.loginButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.loginButton.frame = CGRectMake(20, 294, width, 44);
	[self.loginButton setTitle:@"Connect" forState:UIControlStateNormal];
	[self.loginButton addTarget:self action:@selector(login) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.loginButton];
	self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
	self.spinner.center = CGPointMake(self.view.bounds.size.width / 2.0, 360);
	[self.view addSubview:self.spinner];
	self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 386, width, 72)];
	self.statusLabel.font = [UIFont systemFontOfSize:13];
	self.statusLabel.textColor = [UIColor darkGrayColor];
	self.statusLabel.textAlignment = NSTextAlignmentCenter;
	self.statusLabel.numberOfLines = 0;
	[self.view addSubview:self.statusLabel];
}

- (UITextField *)fieldAtY:(CGFloat)y placeholder:(NSString *)placeholder secure:(BOOL)secure
{
	UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(20, y, self.view.bounds.size.width - 40.0, 44)];
	field.borderStyle = UITextBorderStyleRoundedRect;
	field.placeholder = placeholder;
	field.secureTextEntry = secure;
	field.autocapitalizationType = UITextAutocapitalizationTypeNone;
	field.autocorrectionType = UITextAutocorrectionTypeNo;
	field.delegate = self;
	field.returnKeyType = secure ? UIReturnKeyGo : UIReturnKeyNext;
	[self.view addSubview:field];
	return field;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField
{
	if (textField == self.serverField) [self.tokenField becomeFirstResponder];
	else [self login];
	return YES;
}

- (BOOL)isPrivateHTTPHost:(NSString *)host
{
	if ([host isEqualToString:@"localhost"] || [host isEqualToString:@"::1"]) return YES;
	NSArray *parts = [host componentsSeparatedByString:@"."];
	if ([parts count] != 4) return NO;
	NSInteger first = [[parts objectAtIndex:0] integerValue];
	NSInteger second = [[parts objectAtIndex:1] integerValue];
	NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
	for (NSString *part in parts) {
		if ([part length] == 0 || [part rangeOfCharacterFromSet:nonDigits].location != NSNotFound ||
			[part integerValue] < 0 || [part integerValue] > 255) return NO;
	}
	return first == 10 || first == 127 || (first == 192 && second == 168) ||
		(first == 172 && second >= 16 && second <= 31);
}

- (void)login
{
	NSString *server = [self.serverField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	while ([server hasSuffix:@"/"]) server = [server substringToIndex:[server length] - 1];
	NSString *token = [self.tokenField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	NSURL *serverURL = [NSURL URLWithString:server];
	BOOL https = [server hasPrefix:@"https://"];
	BOOL safeHTTP = [server hasPrefix:@"http://"] && [self isPrivateHTTPHost:serverURL.host];
	if ([server length] == 0 || [token length] == 0 || (!https && !safeHTTP) || [serverURL.host length] == 0) {
		[self showError:@"Enter an HTTPS relay URL (or a private-LAN HTTP URL) and an official access token."];
		return;
	}
	[self.view endEditing:YES];
	self.loginButton.enabled = NO;
	self.statusLabel.text = @"Verifying official API access...";
	[self.spinner startAnimating];
	[APIClient post:@"/api/v1/auth" parameters:@{@"access_token": token} serverURL:server
		 completion:^(id result, NSError *error) {
		self.loginButton.enabled = YES;
		[self.spinner stopAnimating];
		if (error != nil || ![result isKindOfClass:[NSDictionary class]] || [result[@"username"] length] == 0) {
			NSString *message = error ? [APIClient messageForError:error] : @"The relay could not verify this access token.";
			self.statusLabel.text = message;
			[self showError:message];
			return;
		}
		if (![KeychainStore setString:token forKey:@"meta_access_token"] ||
			![KeychainStore setString:result[@"username"] forKey:@"account_username"]) {
			[KeychainStore clearSessionCredentials];
			self.statusLabel.text = @"Sign-in succeeded, but the access token could not be saved in Keychain.";
			[self showError:self.statusLabel.text];
			return;
		}
		NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
		[defaults setObject:server forKey:@"server_url"];
		[defaults synchronize];
		self.statusLabel.text = @"Connected.";
		[[NSNotificationCenter defaultCenter] postNotificationName:@"NyxogramDidLogin" object:nil];
	}];
}

- (void)showError:(NSString *)message
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Nyxogram" message:message delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil];
	[alert show];
}

@end
