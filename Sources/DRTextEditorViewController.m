//
//  DRTextEditorViewController.m
//  DiskR/W
//

#import "DRTextEditorViewController.h"
#import "DRFileSystem.h"

@interface DRTextEditorViewController () <UITextViewDelegate>

@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *initialText;
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, copy) NSString *originalText;
@property (nonatomic, assign) BOOL saved;

@end

@implementation DRTextEditorViewController

- (instancetype)initWithPath:(NSString *)path initialText:(NSString *)text {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _path = [path copy];
        _initialText = [text copy];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.view.backgroundColor = [UIColor blackColor];
    self.title = [self.path lastPathComponent] ?: @"Editor";

    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    UIBarButtonItem *save = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSave
                                                                          target:self
                                                                          action:@selector(saveTapped)];
    self.navigationItem.rightBarButtonItem = save;

    self.textView = [[UITextView alloc] initWithFrame:CGRectZero];
    self.textView.translatesAutoresizingMaskIntoConstraints = NO;
    self.textView.delegate = self;
    self.textView.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.textView.autocorrectionType = UITextAutocorrectionTypeNo;
    self.textView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.textView.spellCheckingType = UITextSpellCheckingTypeNo;
    self.textView.smartQuotesType = UITextSmartQuotesTypeNo;
    self.textView.smartDashesType = UITextSmartDashesTypeNo;
    self.textView.smartInsertDeleteType = UITextSmartInsertDeleteTypeNo;
    self.textView.keyboardType = UIKeyboardTypeASCIICapable;
    self.textView.textContainerInset = UIEdgeInsetsMake(12, 10, 12, 10);
    self.textView.alwaysBounceVertical = YES;
    self.textView.backgroundColor = [UIColor blackColor];
    self.textView.textColor = [UIColor whiteColor];
    self.textView.tintColor = [UIColor colorWithRed:0.20 green:0.95 blue:0.45 alpha:1.0];
    self.textView.keyboardAppearance = UIKeyboardAppearanceDark;
    [self.view addSubview:self.textView];

    UIToolbar *accessory = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    accessory.items = @[
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                                                      target:nil
                                                      action:nil],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self
                                                      action:@selector(dismissKeyboard)]
    ];
    [accessory sizeToFit];
    self.textView.inputAccessoryView = accessory;

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.textView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.textView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.textView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.textView.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],

        [self.spinner.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
    ]];

    if (self.initialText != nil) {
        self.textView.text = self.initialText;
        self.originalText = self.initialText;
    } else {
        [self loadFile];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setToolbarHidden:YES animated:animated];
}

- (void)loadFile {
    [self.spinner startAnimating];
    self.textView.editable = NO;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSData *data = [NSData dataWithContentsOfFile:self.path options:0 error:&error];
        NSString *text = nil;
        if (data) {
            text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (text == nil) {
                text = [[NSString alloc] initWithData:data encoding:NSUTF16StringEncoding];
            }
            if (text == nil && data.length > 0) {
                text = DRHexDump(data, 4096);
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            [self.spinner stopAnimating];
            self.textView.editable = YES;
            if (text != nil) {
                self.textView.text = text;
                self.originalText = text;
            } else {
                self.textView.text = error.localizedDescription ?: @"Unable to read file.";
                self.navigationItem.rightBarButtonItem.enabled = NO;
            }
        });
    });
}

- (BOOL)writeText:(NSString *)text atomically:(BOOL)atomic error:(NSError **)error {
    return [text writeToFile:self.path
                 atomically:atomic
                   encoding:NSUTF8StringEncoding
                      error:error];
}

- (void)saveTapped {
    [self dismissKeyboard];

    NSString *text = self.textView.text ?: @"";

    // Remove immutable flags / data protection first. This is what makes files
    // inside /var/containers/Bundle/Application/<app>/…app editable.
    DRPreparePathForWriting(self.path);

    NSError *error = nil;
    BOOL ok = [self writeText:text atomically:YES error:&error];

    if (!ok) {
        // Atomic writes need a writable parent directory. Retry in place, which
        // only needs write permission on the file itself.
        error = nil;
        ok = [self writeText:text atomically:NO error:&error];
    }

    if (!ok) {
        // Last resort: add the owner write bit and take ownership, then retry.
        DRMakePathWritable(self.path);
        error = nil;
        ok = [self writeText:text atomically:NO error:&error];
    }

    if (ok) {
        self.originalText = text;
        self.saved = YES;
        [self showToast:@"Saved"];
        return;
    }

    NSString *message = [NSString stringWithFormat:@"%@\n\n%@",
                         error.localizedDescription ?: @"Unknown error",
                         DRWriteAccessDescription(self.path)];
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"Save Failed"
                                            message:message
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showToast:(NSString *)message {
    UILabel *toast = [[UILabel alloc] initWithFrame:CGRectZero];
    toast.translatesAutoresizingMaskIntoConstraints = NO;
    toast.text = message;
    toast.textColor = [UIColor whiteColor];
    toast.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    toast.textAlignment = NSTextAlignmentCenter;
    toast.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.78];
    toast.layer.cornerRadius = 14.0;
    toast.clipsToBounds = YES;
    toast.alpha = 0.0;
    [self.view addSubview:toast];

    [NSLayoutConstraint activateConstraints:@[
        [toast.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [toast.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-24],
        [toast.heightAnchor constraintEqualToConstant:40],
        [toast.widthAnchor constraintGreaterThanOrEqualToConstant:110],
    ]];

    [UIView animateWithDuration:0.18 animations:^{
        toast.alpha = 1.0;
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.25
                              delay:1.0
                            options:UIViewAnimationOptionCurveEaseIn
                         animations:^{
            toast.alpha = 0.0;
        } completion:^(BOOL done) {
            [toast removeFromSuperview];
        }];
    }];
}

- (void)dismissKeyboard {
    [self.view endEditing:YES];
}

#pragma mark - UITextViewDelegate

- (void)textViewDidChange:(UITextView *)textView {
    self.saved = NO;
}

@end
