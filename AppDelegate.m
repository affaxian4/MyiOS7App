#import "AppDelegate.h"
#import "FeedViewController.h"
#import "KeychainStore.h"
#import "LoginViewController.h"
#import "ReelsViewController.h"
#import "UploadViewController.h"
#import "ProfileViewController.h"
#import "APIClient.h"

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
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(loginDidComplete:) name:@"NyxogramDidLogin" object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(authenticationExpired:) name:@"NyxogramAuthenticationExpired" object:nil];
	if ([[KeychainStore stringForKey:@"meta_access_token"] length] > 0) {
		[self showTabs];
	} else {
		[self showLogin];
	}
	[self.window makeKeyAndVisible];
	return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)application
{
	if ([[KeychainStore stringForKey:@"meta_access_token"] length] == 0) return;
	[APIClient post:@"/api/v1/auth/refresh" parameters:@{} completion:nil];
}

- (void)loginDidComplete:(NSNotification *)notification
{
	[self showTabs];
}

- (void)authenticationExpired:(NSNotification *)notification
{
	[KeychainStore clearSessionCredentials];
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:@"username"];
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
	ProfileViewController *profile = [[ProfileViewController alloc] init];
	UITabBarController *tabs = [[UITabBarController alloc] init];
	tabs.viewControllers = @[
		[[UINavigationController alloc] initWithRootViewController:feed],
		[[UINavigationController alloc] initWithRootViewController:reels],
		[[UINavigationController alloc] initWithRootViewController:upload],
		[[UINavigationController alloc] initWithRootViewController:profile]
	];
	feed.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Feed" image:nil tag:0];
	reels.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Explore" image:nil tag:1];
	upload.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Upload" image:nil tag:2];
	profile.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Profile" image:nil tag:3];
	[self.window setRootViewController:tabs];
}

@end
