#import "CommentsViewController.h"
#import "APIClient.h"

@interface CommentsViewController ()
@property (nonatomic, copy) NSString *mediaID;
@property (nonatomic, copy) NSArray *comments;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UITextField *commentField;
@property (nonatomic, strong) UIButton *sendButton;
@end

@implementation CommentsViewController

- (id)initWithMediaID:(NSString *)mediaID
{
	self = [super init];
	if (self) {
		_mediaID = [mediaID copy];
		_comments = @[];
	}
	return self;
}

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"Comments";
	self.view.backgroundColor = [UIColor whiteColor];
	CGFloat width = self.view.bounds.size.width;
	self.tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, width, self.view.bounds.size.height - 54) style:UITableViewStylePlain];
	self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.tableView.dataSource = self;
	self.tableView.delegate = self;
	[self.view addSubview:self.tableView];
	self.commentField = [[UITextField alloc] initWithFrame:CGRectMake(8, self.view.bounds.size.height - 48, width - 94, 40)];
	self.commentField.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleWidth;
	self.commentField.borderStyle = UITextBorderStyleRoundedRect;
	self.commentField.placeholder = @"Write a comment";
	self.commentField.delegate = self;
	[self.view addSubview:self.commentField];
	self.sendButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.sendButton.frame = CGRectMake(width - 78, self.view.bounds.size.height - 48, 70, 40);
	self.sendButton.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleLeftMargin;
	[self.sendButton setTitle:@"Post" forState:UIControlStateNormal];
	[self.sendButton addTarget:self action:@selector(postComment) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.sendButton];
	[self loadComments];
}

- (void)loadComments
{
	NSString *path = [NSString stringWithFormat:@"/api/v1/comments/%@", self.mediaID];
	[APIClient get:path completion:^(id result, NSError *error) {
		if (error != nil) {
			[self showError:[APIClient messageForError:error]];
			return;
		}
		self.comments = [result[@"items"] isKindOfClass:[NSArray class]] ? result[@"items"] : @[];
		[self.tableView reloadData];
	}];
}

- (void)postComment
{
	NSString *text = [self.commentField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([text length] == 0) return;
	NSMutableArray *optimistic = [self.comments mutableCopy];
	[optimistic addObject:@{@"id": @"pending", @"text": text, @"username": @"You"}];
	self.comments = optimistic;
	[self.tableView reloadData];
	self.sendButton.enabled = NO;
	NSString *path = [NSString stringWithFormat:@"/api/v1/comments/%@", self.mediaID];
	[APIClient post:path parameters:@{@"text": text} completion:^(id result, NSError *error) {
		self.sendButton.enabled = YES;
		if (error != nil) {
			NSMutableArray *rollback = [self.comments mutableCopy];
			for (NSInteger index = (NSInteger)[rollback count] - 1; index >= 0; index--) {
				if ([rollback[index][@"id"] isEqualToString:@"pending"]) {
					[rollback removeObjectAtIndex:(NSUInteger)index];
					break;
				}
			}
			self.comments = rollback;
			[self.tableView reloadData];
			[self showError:[APIClient messageForError:error]];
			return;
		}
		self.commentField.text = @"";
		[self.commentField resignFirstResponder];
		[self loadComments];
	}];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField
{
	[self postComment];
	return YES;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return [self.comments count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
	return 54.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *identifier = @"NyxogramComment";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
		cell.textLabel.font = [UIFont boldSystemFontOfSize:13];
		cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
		cell.detailTextLabel.numberOfLines = 2;
	}
	NSDictionary *comment = self.comments[indexPath.row];
	cell.textLabel.text = comment[@"username"] ?: @"";
	cell.detailTextLabel.text = comment[@"text"] ?: @"";
	return cell;
}

- (void)showError:(NSString *)message
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Comments" message:message delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil];
	[alert show];
}

@end
