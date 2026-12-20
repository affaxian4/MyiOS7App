#import "FeedViewController.h"
#import "APIClient.h"
#import "KeychainStore.h"
#import "StoryViewController.h"
#import "CommentsViewController.h"
#import <MediaPlayer/MediaPlayer.h>

@interface FeedViewController ()
@property (nonatomic, strong) NSArray *feedItems;
@property (nonatomic, strong) NSArray *storyUsers;
@property (nonatomic, strong) UIScrollView *storyScrollView;
@property (nonatomic, assign) NSInteger lastTappedRow;
@property (nonatomic, assign) NSTimeInterval lastTapTime;
@property (nonatomic, assign) BOOL isLoadingFeed;
@property (nonatomic, assign) BOOL feedHasMore;
@property (nonatomic, strong) UIRefreshControl *pullRefreshControl;
@property (nonatomic, strong) MPMoviePlayerViewController *movieController;
@property (nonatomic, strong) UIView *emptyStateView;
@property (nonatomic, strong) UILabel *emptyStateLabel;
@property (nonatomic, strong) UIButton *emptyRetryButton;
@property (nonatomic, strong) UIButton *footerRetryButton;
@property (nonatomic, copy) NSString *movieMediaID;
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
	Class refreshControlClass = NSClassFromString(@"UIRefreshControl");
	if (refreshControlClass != Nil) {
		self.pullRefreshControl = [[refreshControlClass alloc] init];
		[self.pullRefreshControl addTarget:self action:@selector(refreshFeed) forControlEvents:UIControlEventValueChanged];
		if ([self respondsToSelector:@selector(setRefreshControl:)]) {
			[self performSelector:@selector(setRefreshControl:) withObject:self.pullRefreshControl];
		}
	}
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 88)];
	header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	self.storyScrollView = [[UIScrollView alloc] initWithFrame:header.bounds];
	self.storyScrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	self.storyScrollView.showsHorizontalScrollIndicator = NO;
	[header addSubview:self.storyScrollView];
	self.tableView.tableHeaderView = header;
	self.emptyStateView = [[UIView alloc] initWithFrame:self.tableView.bounds];
	self.emptyStateLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, self.view.bounds.size.height / 2.0 - 42, self.view.bounds.size.width - 48, 52)];
	self.emptyStateLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	self.emptyStateLabel.numberOfLines = 0;
	self.emptyStateLabel.textAlignment = NSTextAlignmentCenter;
	self.emptyStateLabel.textColor = [UIColor grayColor];
	[self.emptyStateView addSubview:self.emptyStateLabel];
	self.emptyRetryButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.emptyRetryButton.frame = CGRectMake((self.view.bounds.size.width - 120) / 2.0, self.view.bounds.size.height / 2.0 + 14, 120, 40);
	self.emptyRetryButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
	[self.emptyRetryButton setTitle:@"Retry" forState:UIControlStateNormal];
	[self.emptyRetryButton addTarget:self action:@selector(refreshFeed) forControlEvents:UIControlEventTouchUpInside];
	[self.emptyStateView addSubview:self.emptyRetryButton];
	self.tableView.backgroundView = self.emptyStateView;
	self.emptyStateLabel.text = @"Loading feed...";
	self.emptyRetryButton.hidden = YES;
	[self refreshFeed];
	[self refreshStories];
}

- (void)refreshFeed
{
	if (self.isLoadingFeed) {
		[self.pullRefreshControl endRefreshing];
		return;
	}
	self.isLoadingFeed = YES;
	[APIClient get:@"/api/v1/feed" completion:^(id result, NSError *error) {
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
			self.emptyStateLabel.text = [self.feedItems count] == 0 ? @"No posts to show." : @"";
			self.emptyRetryButton.hidden = [self.feedItems count] > 0;
			self.tableView.tableFooterView = nil;
			[self.tableView reloadData];
		} else if (error != nil) {
			NSString *message = [APIClient messageForError:error];
			if ([self.feedItems count] == 0) {
				self.emptyStateLabel.text = message;
				self.emptyRetryButton.hidden = NO;
			} else {
				[self showFooterRetry];
			}
		}
		self.isLoadingFeed = NO;
		[self.pullRefreshControl endRefreshing];
	}];
}

- (void)showFooterRetry
{
	if (self.footerRetryButton == nil) {
		self.footerRetryButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
		self.footerRetryButton.frame = CGRectMake(0, 0, self.view.bounds.size.width, 44);
		self.footerRetryButton.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.footerRetryButton setTitle:@"Could not load more posts. Tap to retry." forState:UIControlStateNormal];
		[self.footerRetryButton addTarget:self action:@selector(refreshFeed) forControlEvents:UIControlEventTouchUpInside];
	}
	self.tableView.tableFooterView = self.footerRetryButton;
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
	[APIClient get:@"/api/v1/story" completion:^(id result, NSError *error) {
		if ([result[@"users"] isKindOfClass:[NSArray class]]) {
			self.storyUsers = result[@"users"];
			[self renderStoryTray];
		} else if (error != nil) {
			[self renderStoryRetry:[APIClient messageForError:error]];
		}
	}];
}

- (void)renderStoryRetry:(NSString *)message
{
	for (UIView *view in self.storyScrollView.subviews) [view removeFromSuperview];
	UIButton *retry = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	retry.frame = CGRectMake(8, 18, self.view.bounds.size.width - 16, 48);
	retry.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	retry.titleLabel.numberOfLines = 2;
	[retry setTitle:message ?: @"Stories unavailable. Tap to retry." forState:UIControlStateNormal];
	[retry addTarget:self action:@selector(refreshStories) forControlEvents:UIControlEventTouchUpInside];
	[self.storyScrollView addSubview:retry];
}

- (void)renderStoryTray
{
	for (UIView *view in self.storyScrollView.subviews) [view removeFromSuperview];
	if ([self.storyUsers count] == 0) {
		[self renderStoryRetry:@"No stories to show. Tap to retry."];
		return;
	}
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
	[APIClient post:@"/api/v1/auth/logout" parameters:@{} completion:^(id result, NSError *error) {
		[KeychainStore clearSessionCredentials];
		[[NSNotificationCenter defaultCenter] postNotificationName:@"NyxogramAuthenticationExpired" object:nil];
		if (error != nil) {
			[self showError:[APIClient messageForError:error]];
		}
	}];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return [self.feedItems count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
	return 382.0;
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
		UILabel *imagePlaceholder = [[UILabel alloc] initWithFrame:CGRectMake(0, 40, self.view.bounds.size.width, 250)];
		imagePlaceholder.tag = 104;
		imagePlaceholder.numberOfLines = 0;
		imagePlaceholder.textAlignment = NSTextAlignmentCenter;
		imagePlaceholder.textColor = [UIColor grayColor];
		imagePlaceholder.backgroundColor = [UIColor colorWithWhite:0.94 alpha:1];
		imagePlaceholder.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[cell.contentView insertSubview:imagePlaceholder belowSubview:playButton];
		UIButton *imageRetry = [UIButton buttonWithType:UIButtonTypeRoundedRect];
		imageRetry.frame = CGRectMake(0, 206, self.view.bounds.size.width, 42);
		imageRetry.tag = 105;
		imageRetry.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
		[imageRetry setTitle:@"Retry image" forState:UIControlStateNormal];
		[imageRetry addTarget:self action:@selector(retryFeedImage:) forControlEvents:UIControlEventTouchUpInside];
		[cell.contentView addSubview:imageRetry];
		UIButton *commentsButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
		commentsButton.frame = CGRectMake(10, 338, 106, 34);
		commentsButton.tag = 106;
		commentsButton.autoresizingMask = UIViewAutoresizingFlexibleTopMargin;
		[commentsButton setTitle:@"Comments" forState:UIControlStateNormal];
		[commentsButton addTarget:self action:@selector(openComments:) forControlEvents:UIControlEventTouchUpInside];
		[cell.contentView addSubview:commentsButton];
		UIButton *likeButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
		likeButton.frame = CGRectMake(124, 338, 90, 34);
		likeButton.tag = 107;
		likeButton.autoresizingMask = UIViewAutoresizingFlexibleTopMargin;
		[likeButton addTarget:self action:@selector(likeFeedItem:) forControlEvents:UIControlEventTouchUpInside];
		[cell.contentView addSubview:likeButton];
		UILabel *likeCount = [[UILabel alloc] initWithFrame:CGRectMake(220, 338, 100, 34)];
		likeCount.tag = 108;
		likeCount.font = [UIFont systemFontOfSize:12];
		likeCount.autoresizingMask = UIViewAutoresizingFlexibleTopMargin;
		[cell.contentView addSubview:likeCount];
	}
	NSDictionary *item = self.feedItems[indexPath.row];
	((UILabel *)[cell.contentView viewWithTag:101]).text = item[@"username"] ?: @"";
	((UILabel *)[cell.contentView viewWithTag:102]).text = item[@"caption"] ?: @"";
	UIImageView *photo = (UIImageView *)[cell.contentView viewWithTag:100];
	UILabel *placeholder = (UILabel *)[cell.contentView viewWithTag:104];
	UIButton *imageRetry = (UIButton *)[cell.contentView viewWithTag:105];
	UIButton *playButton = (UIButton *)[cell.contentView viewWithTag:103];
	UIButton *commentsButton = (UIButton *)[cell.contentView viewWithTag:106];
	commentsButton.hidden = [item[@"id"] length] == 0;
	BOOL liked = [item[@"has_liked"] boolValue];
	[(UIButton *)[cell.contentView viewWithTag:107] setTitle:(liked ? @"♥ Liked" : @"♥ Like") forState:UIControlStateNormal];
	((UILabel *)[cell.contentView viewWithTag:108]).text = [NSString stringWithFormat:@"%@ likes", item[@"like_count"] ?: @0];
	playButton.hidden = ![item[@"media_type"] isEqualToString:@"video"] || [item[@"video_url"] length] == 0;
	photo.image = nil;
	photo.accessibilityIdentifier = item[@"image_url"];
	placeholder.hidden = NO;
	placeholder.text = [item[@"image_url"] length] > 0 ? @"Loading image..." : @"Image unavailable";
	imageRetry.hidden = YES;
	[APIClient loadImageAtURL:item[@"image_url"] completionWithError:^(UIImage *image, NSError *error) {
		if ([photo.accessibilityIdentifier isEqualToString:item[@"image_url"]]) {
			photo.image = image;
			placeholder.hidden = image != nil;
			placeholder.text = image != nil ? @"" : @"Image unavailable";
			imageRetry.hidden = image != nil;
		}

		- (void)likeFeedItem:(UIButton *)button
		{
			UITableViewCell *ownerCell = (UITableViewCell *)button.superview.superview;
			NSIndexPath *indexPath = [self.tableView indexPathForCell:ownerCell];
			if (indexPath == nil || indexPath.row >= [self.feedItems count]) return;
			[self toggleLikeAtIndexPath:indexPath];
		}

		- (void)toggleLikeAtIndexPath:(NSIndexPath *)indexPath
		{
			NSMutableDictionary *item = [self.feedItems[indexPath.row] mutableCopy];
			BOOL wasLiked = [item[@"has_liked"] boolValue];
			NSInteger oldCount = [item[@"like_count"] integerValue];
			NSString *mediaID = item[@"id"];
			if ([mediaID length] == 0) return;
			item[@"has_liked"] = @(!wasLiked);
			item[@"like_count"] = @(MAX(0, oldCount + (wasLiked ? -1 : 1)));
			NSMutableArray *updated = [self.feedItems mutableCopy];
			updated[indexPath.row] = item;
			self.feedItems = updated;
			[self.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
			[APIClient post:@"/api/v1/like" parameters:@{@"media_id": mediaID, @"unlike": @(wasLiked)} completion:^(id result, NSError *error) {
				if (error == nil) return;
				for (NSUInteger index = 0; index < [self.feedItems count]; index++) {
					if ([self.feedItems[index][@"id"] isEqualToString:mediaID]) {
						NSMutableDictionary *rollback = [self.feedItems[index] mutableCopy];
						rollback[@"has_liked"] = @(wasLiked);
						rollback[@"like_count"] = @(oldCount);
						NSMutableArray *rollbackItems = [self.feedItems mutableCopy];
						rollbackItems[index] = rollback;
						self.feedItems = rollbackItems;
						NSIndexPath *rollbackPath = [NSIndexPath indexPathForRow:index inSection:0];
						[self.tableView reloadRowsAtIndexPaths:@[rollbackPath] withRowAnimation:UITableViewRowAnimationNone];
						break;
					}
				}
				[self showError:[APIClient messageForError:error]];
			}];
		}

		- (void)openComments:(UIButton *)button
		{
			UITableViewCell *ownerCell = (UITableViewCell *)button.superview.superview;
			NSIndexPath *indexPath = [self.tableView indexPathForCell:ownerCell];
			if (indexPath == nil || indexPath.row >= [self.feedItems count]) return;
			NSString *mediaID = self.feedItems[indexPath.row][@"id"];
			if ([mediaID length] == 0) return;
			CommentsViewController *comments = [[CommentsViewController alloc] initWithMediaID:mediaID];
			[self.navigationController pushViewController:comments animated:YES];
		}
	}];
	cell.selectionStyle = UITableViewCellSelectionStyleNone;
	return cell;
}

- (void)retryFeedImage:(UIButton *)button
{
	UITableViewCell *ownerCell = (UITableViewCell *)button.superview.superview;
	NSIndexPath *indexPath = [self.tableView indexPathForCell:ownerCell];
	if (indexPath == nil || indexPath.row >= [self.feedItems count]) return;
	UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:indexPath];
	if (cell != nil) {
		NSDictionary *item = self.feedItems[indexPath.row];
		NSString *mediaID = item[@"id"];
		UIImageView *photo = (UIImageView *)[cell.contentView viewWithTag:100];
		UILabel *placeholder = (UILabel *)[cell.contentView viewWithTag:104];
		UIButton *retry = (UIButton *)[cell.contentView viewWithTag:105];
		photo.accessibilityIdentifier = mediaID;
		placeholder.hidden = NO;
		placeholder.text = @"Loading image...";
		retry.hidden = YES;
		[APIClient get:[NSString stringWithFormat:@"/api/v1/media/%@", mediaID] completion:^(id refreshed, NSError *error) {
			if (error == nil && [refreshed isKindOfClass:[NSDictionary class]] &&
				[photo.accessibilityIdentifier isEqualToString:mediaID]) {
				NSMutableArray *updated = [self.feedItems mutableCopy];
				updated[indexPath.row] = refreshed;
				self.feedItems = updated;
				[self.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
			} else {
				placeholder.hidden = NO;
				placeholder.text = [APIClient messageForError:error];
				retry.hidden = NO;
			}
		}];
	}
}

- (void)playFeedVideo:(UIButton *)button
{
	UITableViewCell *ownerCell = (UITableViewCell *)button.superview.superview;
	NSIndexPath *indexPath = [self.tableView indexPathForCell:ownerCell];
	if (indexPath == nil || indexPath.row >= [self.feedItems count]) return;
	NSDictionary *item = self.feedItems[indexPath.row];
	NSString *videoURL = item[@"video_url"];
	if ([videoURL length] == 0) return;
	self.movieMediaID = item[@"id"];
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
	NSNumber *reason = notification.userInfo[MPMoviePlayerPlaybackDidFinishReasonUserInfoKey];
	if (reason.integerValue == MPMovieFinishReasonPlaybackError && [self.movieMediaID length] > 0) {
		NSString *mediaID = self.movieMediaID;
		[APIClient get:[NSString stringWithFormat:@"/api/v1/media/%@", mediaID] completion:^(id refreshed, NSError *error) {
			if (error == nil && [refreshed isKindOfClass:[NSDictionary class]]) {
				[self replaceFeedItem:refreshed mediaID:mediaID];
			} else {
				[self showError:[APIClient messageForError:error]];
			}
		}];
	}
}

- (void)replaceFeedItem:(NSDictionary *)item mediaID:(NSString *)mediaID
{
	NSMutableArray *updated = [self.feedItems mutableCopy];
	for (NSUInteger index = 0; index < [updated count]; index++) {
		if ([updated[index][@"id"] isEqualToString:mediaID]) {
			updated[index] = item;
			self.feedItems = updated;
			NSIndexPath *indexPath = [NSIndexPath indexPathForRow:index inSection:0];
			if ([self.tableView cellForRowAtIndexPath:indexPath] != nil) {
				[self.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
			}
			return;
		}
	}
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
	NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
	if (self.lastTappedRow == indexPath.row && now - self.lastTapTime < 0.45) {
		[self toggleLikeAtIndexPath:indexPath];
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
