#import "AppDelegate.h"
#import "FeedViewController.h"
#import "KeychainStore.h"
#import "LoginViewController.h"
#import "ReelsViewController.h"
#import "UploadViewController.h"

@interface AppDelegate ()
- (void)showLogin;
- (void)showTabs;
- (void)loginDidComplete:(NSNotification *)notification;
- (void)authenticationExpired:(NSNotification *)notification;
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions
{
	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(loginDidComplete:) name:@"MyiOS7DidLogin" object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(authenticationExpired:) name:@"MyiOS7AuthenticationExpired" object:nil];
	if ([[KeychainStore stringForKey:@"bridge_token"] length] > 0) {
		[self showTabs];
	} else {
		[self showLogin];
	}
	[self.window makeKeyAndVisible];
	return YES;
}

- (void)loginDidComplete:(NSNotification *)notification
{
	[self showTabs];
}

- (void)authenticationExpired:(NSNotification *)notification
{
	[KeychainStore clearSessionCredentials];
	[self showLogin];
}

- (void)showLogin
{
	[self.window setRootViewController:[[LoginViewController alloc] init]];
}

- (void)showTabs
{
	FeedViewController *feed = [[FeedViewController alloc] init];
	ReelsViewController *reels = [[ReelsViewController alloc] init];
	UploadViewController *upload = [[UploadViewController alloc] init];
	UITabBarController *tabs = [[UITabBarController alloc] init];
	tabs.viewControllers = @[
		[[UINavigationController alloc] initWithRootViewController:feed],
		[[UINavigationController alloc] initWithRootViewController:reels],
		[[UINavigationController alloc] initWithRootViewController:upload]
	];
	feed.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Feed" image:nil tag:0];
	reels.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Reels" image:nil tag:1];
	upload.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Upload" image:nil tag:2];
	[self.window setRootViewController:tabs];
}

@end
