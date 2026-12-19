#import "StoryViewController.h"
#import "APIClient.h"
#import <MediaPlayer/MediaPlayer.h>

@interface StoryViewController ()
@property (nonatomic, copy) NSArray *stories;
@property (nonatomic, assign) NSUInteger index;
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) UILabel *captionLabel;
@property (nonatomic, strong) MPMoviePlayerController *player;
@end

@implementation StoryViewController

- (id)initWithStories:(NSArray *)stories
{
	self = [super init];
	if (self) _stories = [stories copy];
	return self;
}

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor blackColor];
	self.imageView = [[UIImageView alloc] initWithFrame:self.view.bounds];
	self.imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.imageView.contentMode = UIViewContentModeScaleAspectFit;
	[self.view addSubview:self.imageView];
	self.captionLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, self.view.bounds.size.height - 70, self.view.bounds.size.width - 24, 50)];
	self.captionLabel.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleWidth;
	self.captionLabel.textColor = [UIColor whiteColor];
	self.captionLabel.numberOfLines = 2;
	self.captionLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
	[self.view addSubview:self.captionLabel];
	UIButton *close = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	close.frame = CGRectMake(self.view.bounds.size.width - 72, 22, 62, 36);
	close.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;
	[close setTitle:@"Close" forState:UIControlStateNormal];
	[close addTarget:self action:@selector(closeViewer) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:close];
	UISwipeGestureRecognizer *next = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(showNext)];
	next.direction = UISwipeGestureRecognizerDirectionLeft;
	[self.view addGestureRecognizer:next];
	UISwipeGestureRecognizer *previous = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(showPrevious)];
	previous.direction = UISwipeGestureRecognizerDirectionRight;
	[self.view addGestureRecognizer:previous];
	[self showStoryAtIndex:0];
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];
	[self.navigationController setNavigationBarHidden:YES animated:animated];
}

- (void)viewWillDisappear:(BOOL)animated
{
	[super viewWillDisappear:animated];
	[self.navigationController setNavigationBarHidden:NO animated:animated];
}

- (void)showStoryAtIndex:(NSUInteger)index
{
	if (index >= [self.stories count]) {
		[self closeViewer];
		return;
	}
	self.index = index;
	NSDictionary *story = self.stories[index];
	self.captionLabel.text = story[@"caption"] ?: @"";
	[self.player stop];
	[self.player.view removeFromSuperview];
	self.player = nil;
	NSString *videoURL = story[@"video_url"];
	if ([videoURL length] > 0) {
		self.imageView.hidden = YES;
		self.player = [[MPMoviePlayerController alloc] initWithContentURL:[NSURL URLWithString:videoURL]];
		self.player.view.frame = self.view.bounds;
		self.player.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		self.player.controlStyle = MPMovieControlStyleNone;
		[self.view insertSubview:self.player.view belowSubview:self.captionLabel];
		[self.player play];
	} else {
		self.imageView.hidden = NO;
		[APIClient loadImageAtURL:story[@"image_url"] completion:^(UIImage *image) {
			if (self.index == index) self.imageView.image = image;
		}];
	}
}

- (void)showNext
{
	[self showStoryAtIndex:self.index + 1];
}

- (void)showPrevious
{
	if (self.index > 0) [self showStoryAtIndex:self.index - 1];
}

- (void)closeViewer
{
	[self.player stop];
	[self.navigationController popViewControllerAnimated:YES];
}

- (void)dealloc
{
	[self.player stop];
}

@end
