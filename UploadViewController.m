#import "UploadViewController.h"
#import "APIClient.h"

@interface UploadViewController ()
@property (nonatomic, strong) UIImageView *preview;
@property (nonatomic, strong) UITextView *captionView;
@property (nonatomic, strong) UIButton *chooseButton;
@property (nonatomic, strong) UIButton *uploadButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UIImage *selectedImage;
@property (nonatomic, strong) UILabel *statusLabel;
@end

@implementation UploadViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"Upload";
	self.view.backgroundColor = [UIColor whiteColor];
	self.chooseButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.chooseButton.frame = CGRectMake(20, 10, self.view.bounds.size.width - 40, 40);
	self.chooseButton.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.chooseButton setTitle:@"Choose Photo" forState:UIControlStateNormal];
	[self.chooseButton addTarget:self action:@selector(choosePhoto) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.chooseButton];
	self.preview = [[UIImageView alloc] initWithFrame:CGRectMake(20, 58, self.view.bounds.size.width - 40, 170)];
	self.preview.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	self.preview.contentMode = UIViewContentModeScaleAspectFit;
	self.preview.backgroundColor = [UIColor colorWithWhite:0.94 alpha:1];
	[self.view addSubview:self.preview];
	self.captionView = [[UITextView alloc] initWithFrame:CGRectMake(20, 238, self.view.bounds.size.width - 40, 68)];
	self.captionView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	self.captionView.font = [UIFont systemFontOfSize:16];
	self.captionView.layer.borderColor = [UIColor lightGrayColor].CGColor;
	self.captionView.layer.borderWidth = 1.0;
	self.captionView.layer.cornerRadius = 5.0;
	self.captionView.delegate = self;
	[self.view addSubview:self.captionView];
	self.uploadButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.uploadButton.frame = CGRectMake(20, 318, self.view.bounds.size.width - 40, 40);
	self.uploadButton.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.uploadButton setTitle:@"Upload Photo" forState:UIControlStateNormal];
	[self.uploadButton addTarget:self action:@selector(uploadPhoto) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.uploadButton];
	self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
	self.spinner.center = CGPointMake(self.view.bounds.size.width / 2.0, 370);
	[self.view addSubview:self.spinner];
	self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 394, self.view.bounds.size.width - 40, 64)];
	self.statusLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	self.statusLabel.textAlignment = NSTextAlignmentCenter;
	self.statusLabel.numberOfLines = 0;
	self.statusLabel.font = [UIFont systemFontOfSize:13];
	self.statusLabel.textColor = [UIColor darkGrayColor];
	[self.view addSubview:self.statusLabel];
}

- (void)choosePhoto
{
	if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) {
		[self showMessage:@"The photo library is unavailable on this device."];
		return;
	}
	UIImagePickerController *picker = [[UIImagePickerController alloc] init];
	picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
	picker.delegate = self;
	[self presentViewController:picker animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info
{
	self.selectedImage = info[UIImagePickerControllerOriginalImage];
	self.preview.image = self.selectedImage;
	self.statusLabel.text = @"";
	[self.uploadButton setTitle:@"Upload Photo" forState:UIControlStateNormal];
	[picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker
{
	[picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)uploadPhoto
{
	if (self.selectedImage == nil) {
		[self showMessage:@"Choose a photo first."];
		return;
	}
	self.uploadButton.enabled = NO;
	self.statusLabel.text = @"Uploading...";
	[self.spinner startAnimating];
	[APIClient uploadImage:self.selectedImage caption:self.captionView.text completion:^(id result, NSError *error) {
		self.uploadButton.enabled = YES;
		[self.spinner stopAnimating];
		if (error != nil) {
			[self.uploadButton setTitle:@"Retry Upload" forState:UIControlStateNormal];
			self.statusLabel.text = [APIClient messageForError:error];
			[self showMessage:[APIClient messageForError:error]];
		}
		else {
			self.captionView.text = @"";
			self.selectedImage = nil;
			self.preview.image = nil;
			[self.uploadButton setTitle:@"Upload Photo" forState:UIControlStateNormal];
			self.statusLabel.text = @"Upload complete.";
			[self showMessage:@"Photo uploaded."];
		}
	}];
}

- (void)showMessage:(NSString *)message
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Upload" message:message delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil];
	[alert show];
}

@end
