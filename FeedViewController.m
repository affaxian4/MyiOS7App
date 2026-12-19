#import "FeedViewController.h"
#import "APIClient.h"
#import "KeychainStore.h"
#import "StoryViewController.h"

@interface FeedViewController ()
@property (nonatomic, strong) NSArray *feedItems;
@property (nonatomic, strong) NSArray *storyUsers;
@property (nonatomic, strong) UIScrollView *storyScrollView;
@property (nonatomic, assign) NSInteger lastTappedRow;
@property (nonatomic, assign) NSTimeInterval lastTapTime;
@end

@implementation FeedViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"Feed";
	self.feedItems = @[];
	self.storyUsers = @[];
	self.lastTappedRow = -1;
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
	[APIClient get:@"/api/feed" completion:^(id result, NSError *error) {
		if ([result[@"items"] isKindOfClass:[NSArray class]]) {
			self.feedItems = result[@"items"];
			[self.tableView reloadData];
		} else if (error != nil) {
			[self showError:error.localizedDescription];
		}
		[self.refreshControl endRefreshing];
	}];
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
	}
	NSDictionary *item = self.feedItems[indexPath.row];
	((UILabel *)[cell.contentView viewWithTag:101]).text = item[@"username"] ?: @"";
	((UILabel *)[cell.contentView viewWithTag:102]).text = item[@"caption"] ?: @"";
	UIImageView *photo = (UIImageView *)[cell.contentView viewWithTag:100];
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
