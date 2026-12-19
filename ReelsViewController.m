#import "ReelsViewController.h"
#import "APIClient.h"
#import <MediaPlayer/MediaPlayer.h>

@interface ReelsViewController ()
@property (nonatomic, strong) NSArray *items;
@property (nonatomic, assign) NSUInteger index;
@property (nonatomic, strong) MPMoviePlayerController *player;
@property (nonatomic, strong) UILabel *captionLabel;
@property (nonatomic, strong) UIButton *likeButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@end

@implementation ReelsViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"Reels";
	self.view.backgroundColor = [UIColor blackColor];
	self.items = @[];
	self.captionLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, self.view.bounds.size.height - 100, self.view.bounds.size.width - 90, 72)];
	self.captionLabel.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleWidth;
	self.captionLabel.textColor = [UIColor whiteColor];
	self.captionLabel.numberOfLines = 3;
	self.captionLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
	[self.view addSubview:self.captionLabel];
	self.likeButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.likeButton.frame = CGRectMake(self.view.bounds.size.width - 72, self.view.bounds.size.height - 82, 60, 44);
	self.likeButton.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleLeftMargin;
	[self.likeButton setTitle:@"Like" forState:UIControlStateNormal];
	[self.likeButton addTarget:self action:@selector(likeCurrent) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.likeButton];
	self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
	self.spinner.center = CGPointMake(self.view.bounds.size.width / 2.0, self.view.bounds.size.height / 2.0);
	self.spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
		UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
	[self.view addSubview:self.spinner];
	UISwipeGestureRecognizer *up = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(nextReel)];
	up.direction = UISwipeGestureRecognizerDirectionUp;
	[self.view addGestureRecognizer:up];
	UISwipeGestureRecognizer *down = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(previousReel)];
	down.direction = UISwipeGestureRecognizerDirectionDown;
	[self.view addGestureRecognizer:down];
	[self loadReels];
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];
	[self.navigationController setNavigationBarHidden:YES animated:animated];
	[self.player play];
}

- (void)viewWillDisappear:(BOOL)animated
{
	[super viewWillDisappear:animated];
	[self.navigationController setNavigationBarHidden:NO animated:animated];
	[self.player stop];
}

- (void)loadReels
{
	[self.spinner startAnimating];
	[APIClient get:@"/api/reels" completion:^(id result, NSError *error) {
		[self.spinner stopAnimating];
		if ([result[@"items"] isKindOfClass:[NSArray class]]) {
			self.items = result[@"items"];
			self.index = 0;
			[self showReel];
		} else if (error != nil) {
			[self showError:error.localizedDescription];
		}
	}];
}

- (void)showReel
{
	[self.player stop];
	[self.player.view removeFromSuperview];
	self.player = nil;
	if (self.index >= [self.items count]) {
		self.captionLabel.text = @"No more Reels.";
		return;
	}
	NSDictionary *item = self.items[self.index];
	NSString *url = item[@"video_url"];
	self.captionLabel.text = item[@"caption"] ?: @"";
	if ([url length] == 0) {
		self.captionLabel.text = @"This Reel has no playable video.";
		return;
	}
	self.player = [[MPMoviePlayerController alloc] initWithContentURL:[NSURL URLWithString:url]];
	self.player.view.frame = self.view.bounds;
	self.player.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.player.controlStyle = MPMovieControlStyleNone;
	[self.view insertSubview:self.player.view belowSubview:self.captionLabel];
	[self.player play];
}

- (void)nextReel
{
	if (self.index + 1 < [self.items count]) {
		self.index++;
		[self showReel];
	}
}

- (void)previousReel
{
	if (self.index > 0) {
		self.index--;
		[self showReel];
	}
}

- (void)likeCurrent
{
	if (self.index >= [self.items count]) return;
	NSDictionary *item = self.items[self.index];
	[APIClient post:@"/api/like" parameters:@{@"media_id": item[@"id"] ?: @""} completion:^(id result, NSError *error) {
		if (error != nil) [self showError:error.localizedDescription];
		else [self.likeButton setTitle:@"Liked" forState:UIControlStateNormal];
	}];
}

- (void)showError:(NSString *)message
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Reels" message:message delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil];
	[alert show];
}

- (void)dealloc
{
	[self.player stop];
}

@end
