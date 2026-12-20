#import "FeedViewController.h"
#import "APIClient.h"
#import "KeychainStore.h"
#import "StoryViewController.h"
#import <MediaPlayer/MediaPlayer.h>

@interface FeedViewController ()
@property (nonatomic, strong) NSArray *feedItems;
@property (nonatomic, strong) NSArray *storyUsers;
@property (nonatomic, strong) UIScrollView *storyScrollView;
@property (nonatomic, assign) NSInteger lastTappedRow;
@property (nonatomic, assign) NSTimeInterval lastTapTime;
@property (nonatomic, assign) BOOL isLoadingFeed;
@property (nonatomic, assign) BOOL feedHasMore;
@property (nonatomic, strong) MPMoviePlayerViewController *movieController;
@end

@implementation FeedViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"Feed";
	self.feedItems = @[];
	self.storyUsers = @[];
	self.lastTappedRow = -1;
	self.feedHasMore = YES;
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Log Out"
		style:UIBarButtonItemStyleBordered target:self action:@selector(logOut)];
	self.refreshControl = [[UIRefreshControl alloc] init];
	[self.refreshControl addTarget:self action:@selector(refreshFeed) forControlEvents:UIControlEventValueChanged];
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 88)];
	header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	self.storyScrollView = [[UIScrollView alloc] initWithFrame:header.bounds];
	self.storyScrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	self.storyScrollView.showsHorizontalScrollIndicator = NO;
	[header addSubview:self.storyScrollView];
	self.tableView.tableHeaderView = header;
	[self refreshFeed];
	[self refreshStories];
}

- (void)refreshFeed
{
	if (self.isLoadingFeed) {
		[self.refreshControl endRefreshing];
		return;
	}
	self.isLoadingFeed = YES;
	[APIClient get:@"/api/feed" completion:^(id result, NSError *error) {
		NSArray *receivedItems = [result[@"items"] isKindOfClass:[NSArray class]] ? result[@"items"] : nil;
		if (receivedItems != nil) {
			NSMutableArray *combined = [self.feedItems mutableCopy];
			NSMutableSet *knownIDs = [NSMutableSet set];
			for (NSDictionary *item in combined) {
				if ([item[@"id"] length] > 0) [knownIDs addObject:item[@"id"]];
			}
			for (NSDictionary *item in receivedItems) {
				NSString *mediaID = item[@"id"];
				if ([mediaID length] > 0 && ![knownIDs containsObject:mediaID]) {
					[knownIDs addObject:mediaID];
					[combined addObject:item];
				}
			}
			self.feedItems = combined;
			self.feedHasMore = [result[@"has_more"] boolValue] && [receivedItems count] > 0;
			[self.tableView reloadData];
		} else if (error != nil) {
			[self showError:error.localizedDescription];
		}
		self.isLoadingFeed = NO;
		[self.refreshControl endRefreshing];
	}];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView
{
	if (scrollView != self.tableView || self.isLoadingFeed || !self.feedHasMore) return;
	CGFloat distanceToBottom = scrollView.contentSize.height - (scrollView.contentOffset.y + scrollView.bounds.size.height);
	if (distanceToBottom < scrollView.bounds.size.height * 1.5) {
		[self refreshFeed];
	}
}

- (void)refreshStories
{
	[APIClient get:@"/api/stories" completion:^(id result, NSError *error) {
		if ([result[@"users"] isKindOfClass:[NSArray class]]) {
			self.storyUsers = result[@"users"];
			[self renderStoryTray];
		}
	}];
}

- (void)renderStoryTray
{
	for (UIView *view in self.storyScrollView.subviews) [view removeFromSuperview];
	CGFloat x = 8.0;
	for (NSDictionary *user in self.storyUsers) {
		UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
		button.frame = CGRectMake(x, 6, 70, 76);
		button.tag = [self.storyUsers indexOfObject:user];
		[button addTarget:self action:@selector(openStory:) forControlEvents:UIControlEventTouchUpInside];
		UIImageView *avatar = [[UIImageView alloc] initWithFrame:CGRectMake(8, 0, 54, 54)];
		avatar.layer.cornerRadius = 27.0;
		avatar.layer.masksToBounds = YES;
		avatar.backgroundColor = [UIColor lightGrayColor];
		[button addSubview:avatar];
		[APIClient loadImageAtURL:user[@"profile_picture_url"] completion:^(UIImage *image) {
			if (image != nil) avatar.image = image;
		}];
		UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(0, 56, 70, 18)];
		name.text = user[@"username"] ?: @"Story";
		name.font = [UIFont systemFontOfSize:10];
		name.textAlignment = NSTextAlignmentCenter;
		name.lineBreakMode = NSLineBreakByTruncatingTail;
		[button addSubview:name];
		[self.storyScrollView addSubview:button];
		x += 76.0;
	}
	self.storyScrollView.contentSize = CGSizeMake(x, 82);
}

- (void)openStory:(UIButton *)button
{
	if (button.tag >= [self.storyUsers count]) return;
	NSArray *stories = self.storyUsers[button.tag][@"items"];
	if ([stories isKindOfClass:[NSArray class]] && [stories count] > 0) {
		StoryViewController *viewer = [[StoryViewController alloc] initWithStories:stories];
		viewer.hidesBottomBarWhenPushed = YES;
		[self.navigationController pushViewController:viewer animated:YES];
	}
}

- (void)logOut
{
	[APIClient post:@"/api/logout" parameters:@{} completion:^(id result, NSError *error) {
		if (error != nil) {
			[self showError:error.localizedDescription];
			return;
		}
		[KeychainStore removeValueForKey:@"bridge_token"];
		[KeychainStore removeValueForKey:@"instagram_password"];
		[[NSNotificationCenter defaultCenter] postNotificationName:@"MyiOS7AuthenticationExpired" object:nil];
	}];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return [self.feedItems count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
	return 340.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *identifier = @"FeedCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
		UIImageView *photo = [[UIImageView alloc] initWithFrame:CGRectMake(0, 40, self.view.bounds.size.width, 250)];
		photo.tag = 100;
		photo.contentMode = UIViewContentModeScaleAspectFit;
		photo.backgroundColor = [UIColor colorWithWhite:0.94 alpha:1];
		photo.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[cell.contentView addSubview:photo];
		UILabel *user = [[UILabel alloc] initWithFrame:CGRectMake(10, 4, self.view.bounds.size.width - 20, 32)];
		user.tag = 101;
		user.font = [UIFont boldSystemFontOfSize:14];
		user.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[cell.contentView addSubview:user];
		UILabel *caption = [[UILabel alloc] initWithFrame:CGRectMake(10, 294, self.view.bounds.size.width - 20, 40)];
		caption.tag = 102;
		caption.numberOfLines = 2;
		caption.font = [UIFont systemFontOfSize:12];
		caption.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[cell.contentView addSubview:caption];
		UIButton *playButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
		playButton.frame = CGRectMake(10, 252, 138, 30);
		playButton.tag = 103;
		playButton.autoresizingMask = UIViewAutoresizingFlexibleTopMargin;
		playButton.backgroundColor = [UIColor colorWithWhite:0 alpha:0.72];
		[playButton setTitle:@"▶ Play Video" forState:UIControlStateNormal];
		[playButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
		[playButton addTarget:self action:@selector(playFeedVideo:) forControlEvents:UIControlEventTouchUpInside];
		[cell.contentView addSubview:playButton];
	}
	NSDictionary *item = self.feedItems[indexPath.row];
	((UILabel *)[cell.contentView viewWithTag:101]).text = item[@"username"] ?: @"";
	((UILabel *)[cell.contentView viewWithTag:102]).text = item[@"caption"] ?: @"";
	UIImageView *photo = (UIImageView *)[cell.contentView viewWithTag:100];
	UIButton *playButton = (UIButton *)[cell.contentView viewWithTag:103];
	playButton.hidden = ![item[@"media_type"] isEqualToString:@"video"] || [item[@"video_url"] length] == 0;
	playButton.tag = indexPath.row;
	photo.image = nil;
	photo.accessibilityIdentifier = item[@"image_url"];
	[APIClient loadImageAtURL:item[@"image_url"] completion:^(UIImage *image) {
		if ([photo.accessibilityIdentifier isEqualToString:item[@"image_url"]]) {
			photo.image = image;
		}
	}];
	cell.selectionStyle = UITableViewCellSelectionStyleNone;
	return cell;
}

- (void)playFeedVideo:(UIButton *)button
{
	if (button.tag >= [self.feedItems count]) return;
	NSDictionary *item = self.feedItems[button.tag];
	NSString *videoURL = item[@"video_url"];
	if ([videoURL length] == 0) return;
	self.movieController = [[MPMoviePlayerViewController alloc] initWithContentURL:[NSURL URLWithString:videoURL]];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(moviePlaybackFinished:)
		name:MPMoviePlayerPlaybackDidFinishNotification object:self.movieController.moviePlayer];
	[self presentMoviePlayerViewControllerAnimated:self.movieController];
}

- (void)moviePlaybackFinished:(NSNotification *)notification
{
	[[NSNotificationCenter defaultCenter] removeObserver:self
		name:MPMoviePlayerPlaybackDidFinishNotification object:notification.object];
	[self dismissMoviePlayerViewControllerAnimated];
	self.movieController = nil;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
	NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
	if (self.lastTappedRow == indexPath.row && now - self.lastTapTime < 0.45) {
		NSDictionary *item = self.feedItems[indexPath.row];
		[APIClient post:@"/api/like" parameters:@{@"media_id": item[@"id"] ?: @""} completion:^(id result, NSError *error) {
			if (error != nil) [self showError:error.localizedDescription];
		}];
		self.lastTappedRow = -1;
	} else {
		self.lastTappedRow = indexPath.row;
		self.lastTapTime = now;
	}
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
}

- (void)showError:(NSString *)message
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Feed" message:message delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil];
	[alert show];
}

@end
