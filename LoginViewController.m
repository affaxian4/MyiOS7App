#import "LoginViewController.h"
#import "KeychainStore.h"
#import "APIClient.h"

@interface LoginViewController ()
@property (nonatomic, strong) UITextField *serverField;
@property (nonatomic, strong) UITextField *usernameField;
@property (nonatomic, strong) UITextField *passwordField;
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
	title.text = @"Instagram Bridge";
	title.textAlignment = NSTextAlignmentCenter;
	title.font = [UIFont boldSystemFontOfSize:24];
	[self.view addSubview:title];

	self.serverField = [self fieldAtY:128 placeholder:@"Server URL (http://192.168.1.100:5000)" secure:NO];
	self.serverField.text = [[NSUserDefaults standardUserDefaults] stringForKey:@"server_url"] ?: @"http://192.168.1.100:5000";
	self.usernameField = [self fieldAtY:184 placeholder:@"Instagram username" secure:NO];
	self.usernameField.text = [[NSUserDefaults standardUserDefaults] stringForKey:@"username"];
	self.passwordField = [self fieldAtY:240 placeholder:@"Instagram password" secure:YES];
	self.passwordField.text = [KeychainStore stringForKey:@"instagram_password"];
	self.loginButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.loginButton.frame = CGRectMake(20, 306, width, 44);
	[self.loginButton setTitle:@"Log In" forState:UIControlStateNormal];
	[self.loginButton addTarget:self action:@selector(login) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.loginButton];
	self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
	self.spinner.center = CGPointMake(self.view.bounds.size.width / 2.0, 372);
	[self.view addSubview:self.spinner];
	self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 398, width, 72)];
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
	if (textField == self.serverField) [self.usernameField becomeFirstResponder];
	else if (textField == self.usernameField) [self.passwordField becomeFirstResponder];
	else [self login];
	return YES;
}

- (void)login
{
	NSString *server = [self.serverField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	while ([server hasSuffix:@"/"]) server = [server substringToIndex:[server length] - 1];
	NSString *username = [self.usernameField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	NSString *password = self.passwordField.text;
	NSURL *serverURL = [NSURL URLWithString:server];
	if ([server length] == 0 || [username length] == 0 || [password length] == 0 ||
		!([server hasPrefix:@"http://"] || [server hasPrefix:@"https://"]) ||
		[serverURL.host length] == 0) {
		[self showError:@"Enter a valid server URL, username, and password."];
		return;
	}
	[self.view endEditing:YES];
	self.loginButton.enabled = NO;
	self.statusLabel.text = @"Connecting to bridge…";
	[self.spinner startAnimating];
	[APIClient post:@"/api/login" parameters:@{@"username": username, @"password": password} serverURL:server
		 completion:^(id result, NSError *error) {
		NSString *token = [result isKindOfClass:[NSDictionary class]] ? result[@"access_token"] : nil;
		if (error == nil && [token length] > 0) {
			[self finishLoginWithToken:token error:nil server:server username:username password:password];
		} else {
			NSError *loginError = error ?: [NSError errorWithDomain:APIClientErrorDomain code:APIClientErrorInvalidResponse
				userInfo:@{NSLocalizedDescriptionKey: @"The bridge did not return a session token. Retry sign-in."}];
			[self finishLoginWithToken:nil error:loginError server:server username:username password:password];
		}
	}];
}

- (void)finishLoginWithToken:(NSString *)token error:(NSError *)error server:(NSString *)server username:(NSString *)username password:(NSString *)password
{
	self.loginButton.enabled = YES;
	[self.spinner stopAnimating];
	if (error != nil) {
		NSString *message = [APIClient messageForError:error];
		self.statusLabel.text = message;
		[self showError:message];
		return;
	}
	BOOL savedToken = [KeychainStore setString:token forKey:@"bridge_token"];
	BOOL savedPassword = [KeychainStore setString:password forKey:@"instagram_password"];
	if (!savedToken || !savedPassword) {
		[KeychainStore clearSessionCredentials];
		NSString *message = @"Sign-in succeeded, but credentials could not be saved securely. Check Keychain access and retry.";
		self.statusLabel.text = message;
		[self showError:message];
		return;
	}
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	[defaults setObject:server forKey:@"server_url"];
	[defaults setObject:username forKey:@"username"];
	[defaults synchronize];
	self.statusLabel.text = @"Signed in.";
	[[NSNotificationCenter defaultCenter] postNotificationName:@"MyiOS7DidLogin" object:nil];
}

- (void)showError:(NSString *)message
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Sign In" message:message delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil];
	[alert show];
}

@end
