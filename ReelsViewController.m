#import "ReelsViewController.h"
#import "APIClient.h"
#import <MediaPlayer/MediaPlayer.h>

@interface ReelsViewController ()
@property (nonatomic, strong) NSArray *items;
@property (nonatomic, assign) NSUInteger index;
@property (nonatomic, strong) MPMoviePlayerController *player;
@property (nonatomic, strong) UILabel *captionLabel;
@property (nonatomic, strong) UILabel *likeCountLabel;
@property (nonatomic, strong) UIButton *likeButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, assign) BOOL isLoadingReels;
@property (nonatomic, assign) BOOL reelsHaveMore;
@property (nonatomic, assign) BOOL advanceAfterLoad;
@property (nonatomic, assign) BOOL isUpdatingLike;
@property (nonatomic, strong) UIButton *retryButton;
@property (nonatomic, assign) BOOL retryingPagination;
@end

@implementation ReelsViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"Reels";
	self.view.backgroundColor = [UIColor blackColor];
	self.items = @[];
	self.reelsHaveMore = YES;
	self.captionLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, self.view.bounds.size.height - 108, self.view.bounds.size.width - 142, 72)];
	self.captionLabel.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleWidth;
	self.captionLabel.textColor = [UIColor whiteColor];
	self.captionLabel.numberOfLines = 3;
	self.captionLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
	[self.view addSubview:self.captionLabel];
	self.likeCountLabel = [[UILabel alloc] initWithFrame:CGRectMake(self.view.bounds.size.width - 122, self.view.bounds.size.height - 101, 108, 24)];
	self.likeCountLabel.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleLeftMargin;
	self.likeCountLabel.textColor = [UIColor whiteColor];
	self.likeCountLabel.textAlignment = NSTextAlignmentCenter;
	self.likeCountLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
	[self.view addSubview:self.likeCountLabel];
	self.likeButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.likeButton.frame = CGRectMake(self.view.bounds.size.width - 122, self.view.bounds.size.height - 72, 108, 44);
	self.likeButton.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleLeftMargin;
	[self.likeButton setTitle:@"Like" forState:UIControlStateNormal];
	[self.likeButton addTarget:self action:@selector(likeCurrent) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.likeButton];
	self.retryButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.retryButton.frame = CGRectMake(20, self.view.bounds.size.height / 2.0 + 34, self.view.bounds.size.width - 40, 42);
	self.retryButton.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.retryButton setTitle:@"Retry media" forState:UIControlStateNormal];
	[self.retryButton addTarget:self action:@selector(retryCurrentMedia) forControlEvents:UIControlEventTouchUpInside];
	self.retryButton.hidden = YES;
	[self.view addSubview:self.retryButton];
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
	[[NSNotificationCenter defaultCenter] removeObserver:self
		name:MPMoviePlayerPlaybackDidFinishNotification object:self.player];
	[self.player stop];
}

- (void)loadReels
{
	if (self.isLoadingReels || !self.reelsHaveMore) return;
	self.isLoadingReels = YES;
	NSUInteger previousCount = [self.items count];
	[self.spinner startAnimating];
	[APIClient get:@"/api/v1/reels" completion:^(id result, NSError *error) {
		self.isLoadingReels = NO;
		[self.spinner stopAnimating];
		if ([result[@"items"] isKindOfClass:[NSArray class]]) {
			NSArray *received = result[@"items"];
			NSMutableArray *combined = [self.items mutableCopy];
			NSMutableSet *knownIDs = [NSMutableSet set];
			for (NSDictionary *item in combined) {
				if ([item[@"id"] length] > 0) [knownIDs addObject:item[@"id"]];
			}
			for (NSDictionary *item in received) {
				NSString *mediaID = item[@"id"];
				if ([mediaID length] > 0 && ![knownIDs containsObject:mediaID]) {
					[knownIDs addObject:mediaID];
					[combined addObject:item];
				}
			}
			self.items = combined;
			self.reelsHaveMore = [result[@"has_more"] boolValue] && [received count] > 0;
			if (previousCount == 0) {
				self.index = 0;
				[self showReel];
			} else if (self.advanceAfterLoad && [self.items count] > previousCount) {
				self.index++;
				self.advanceAfterLoad = NO;
				[self showReel];
			} else if (self.advanceAfterLoad) {
				self.advanceAfterLoad = NO;
				self.captionLabel.text = @"No more Reels.";
			}
		} else if (error != nil) {
			self.advanceAfterLoad = NO;
			self.retryingPagination = YES;
			self.captionLabel.text = [APIClient messageForError:error];
			self.retryButton.hidden = NO;
		}
	}];
}

- (void)showReel
{
	[[NSNotificationCenter defaultCenter] removeObserver:self
		name:MPMoviePlayerPlaybackDidFinishNotification object:self.player];
	[self.player stop];
	[self.player.view removeFromSuperview];
	self.player = nil;
	if (self.index >= [self.items count]) {
		self.captionLabel.text = @"No more Reels.";
		return;
	}
	NSDictionary *item = self.items[self.index];
	self.retryButton.hidden = YES;
	BOOL liked = [item[@"has_liked"] boolValue];
	[self.likeButton setTitle:liked ? @"♥ Liked" : @"♥ Like" forState:UIControlStateNormal];
	self.likeCountLabel.text = [NSString stringWithFormat:@"%@", item[@"like_count"] ?: @0];
	NSString *url = item[@"video_url"];
	self.captionLabel.text = item[@"caption"] ?: @"";
	if ([url length] == 0) {
		self.captionLabel.text = @"This Reel has no playable video.";
		self.retryButton.hidden = NO;
		return;
	}
	self.player = [[MPMoviePlayerController alloc] initWithContentURL:[NSURL URLWithString:url]];
	self.player.view.frame = self.view.bounds;
	self.player.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.player.controlStyle = MPMovieControlStyleNone;
	[self.view insertSubview:self.player.view belowSubview:self.captionLabel];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(moviePlaybackFinished:)
		name:MPMoviePlayerPlaybackDidFinishNotification object:self.player];
	[self.player play];
	if (self.index + 2 >= [self.items count] && self.reelsHaveMore && !self.isLoadingReels) {
		[self loadReels];
	}
}

- (void)retryCurrentMedia
{
	if (self.retryingPagination) {
		self.retryingPagination = NO;
		self.reelsHaveMore = YES;
		[self loadReels];
		return;
	}
	if (self.index >= [self.items count]) {
		self.reelsHaveMore = YES;
		[self loadReels];
		return;
	}
	NSDictionary *item = self.items[self.index];
	NSString *mediaID = item[@"id"];
	if ([mediaID length] == 0) {
		[self showError:@"This Reel has no media identifier to refresh."];
		return;
	}
	self.retryButton.enabled = NO;
	[APIClient get:[NSString stringWithFormat:@"/api/v1/media/%@", mediaID] completion:^(id refreshed, NSError *error) {
		self.retryButton.enabled = YES;
		if (error != nil || ![refreshed isKindOfClass:[NSDictionary class]]) {
			self.captionLabel.text = [APIClient messageForError:error];
			self.retryButton.hidden = NO;
			return;
		}
		NSMutableArray *updated = [self.items mutableCopy];
		updated[self.index] = refreshed;
		self.items = updated;
		[self showReel];
	}];
}

- (void)moviePlaybackFinished:(NSNotification *)notification
{
	NSNumber *reason = notification.userInfo[MPMoviePlayerPlaybackDidFinishReasonUserInfoKey];
	if (reason.integerValue == MPMovieFinishReasonPlaybackError) {
		self.retryingPagination = NO;
		self.captionLabel.text = @"Reel playback failed. Tap retry to refresh its media URL.";
		self.retryButton.hidden = NO;
	}
}

- (void)nextReel
{
	if (self.index + 1 < [self.items count]) {
		self.index++;
		[self showReel];
	} else if (self.reelsHaveMore) {
		self.advanceAfterLoad = YES;
		if (!self.isLoadingReels) [self loadReels];
	} else {
		self.captionLabel.text = @"No more Reels.";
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
	if (self.index >= [self.items count] || self.isUpdatingLike) return;
	NSMutableDictionary *item = [self.items[self.index] mutableCopy];
	BOOL wasLiked = [item[@"has_liked"] boolValue];
	NSInteger oldCount = [item[@"like_count"] integerValue];
	NSString *mediaID = item[@"id"];
	item[@"has_liked"] = @(!wasLiked);
	item[@"like_count"] = @(MAX(0, oldCount + (wasLiked ? -1 : 1)));
	NSMutableArray *updatedItems = [self.items mutableCopy];
	updatedItems[self.index] = item;
	self.items = updatedItems;
	self.isUpdatingLike = YES;
	self.likeButton.enabled = NO;
	[self.likeButton setTitle:wasLiked ? @"♥ Like" : @"♥ Liked" forState:UIControlStateNormal];
	self.likeCountLabel.text = [NSString stringWithFormat:@"%@", item[@"like_count"]];
	[APIClient post:@"/api/v1/like" parameters:@{@"media_id": mediaID ?: @"", @"unlike": @(wasLiked)} completion:^(id result, NSError *error) {
		self.isUpdatingLike = NO;
		self.likeButton.enabled = YES;
		if (error != nil) {
			if (self.index < [self.items count] && [self.items[self.index][@"id"] isEqualToString:mediaID]) {
				NSMutableDictionary *rollback = [self.items[self.index] mutableCopy];
				rollback[@"has_liked"] = @(wasLiked);
				rollback[@"like_count"] = @(oldCount);
				NSMutableArray *rollbackItems = [self.items mutableCopy];
				rollbackItems[self.index] = rollback;
				self.items = rollbackItems;
				[self.likeButton setTitle:wasLiked ? @"♥ Liked" : @"♥ Like" forState:UIControlStateNormal];
				self.likeCountLabel.text = [NSString stringWithFormat:@"%ld", (long)oldCount];
			}
			[self showError:[APIClient messageForError:error]];
		}
	}];
}

- (void)showError:(NSString *)message
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Reels" message:message delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil];
	[alert show];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[self.player stop];
}

@end
