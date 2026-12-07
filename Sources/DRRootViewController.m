//
//  DRRootViewController.m
//  DiskR/W
//
//  Runs the darksword kernel exploit in-process and shows its live log.
//  The manual kernel read/write panel has been removed; filesystem work is
//  done from the File Manager tab once access is ready.
//

#import "DRRootViewController.h"
#import "DRExploitManager.h"
#import "LogTextView.h"

static UIColor *dr_text(void)   { return [UIColor whiteColor]; }
static UIColor *dr_dim(void)    { return [UIColor colorWithWhite:0.55 alpha:1.0]; }
static UIColor *dr_stroke(void) { return [UIColor colorWithWhite:0.22 alpha:1.0]; }

@interface DRRootViewController ()
@property (nonatomic, strong) LogTextView *logView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *baseLabel;
@end

@implementation DRRootViewController

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.view.backgroundColor = [UIColor blackColor];

    [self buildInterface];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(exploitStateChanged:)
                                                 name:DRExploitStateChangedNotification
                                               object:nil];
    [[DRExploitManager shared] start];
    [self refreshStatus];
}

#pragma mark - UI

- (UILabel *)labelWithText:(NSString *)text size:(CGFloat)size color:(UIColor *)color bold:(BOOL)bold {
    UILabel *l = [[UILabel alloc] init];
    l.text = text;
    l.textColor = color;
    l.font = [UIFont monospacedSystemFontOfSize:size
                                         weight:bold ? UIFontWeightBold : UIFontWeightRegular];
    return l;
}

- (void)buildInterface {
    UIStackView *root = [[UIStackView alloc] init];
    root.axis = UILayoutConstraintAxisVertical;
    root.spacing = 10;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:root];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [root.topAnchor constraintEqualToAnchor:safe.topAnchor constant:10],
        [root.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:14],
        [root.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-14],
        [root.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8],
    ]];

    UILabel *title = [self labelWithText:@"DiskR/W" size:27 color:dr_text() bold:YES];
    UILabel *subtitle = [self labelWithText:@"darksword kernel exploit • in-process root + filesystem access"
                                      size:10 color:dr_dim() bold:NO];
    subtitle.numberOfLines = 0;
    [root addArrangedSubview:title];
    [root addArrangedSubview:subtitle];

    self.statusLabel = [self labelWithText:@"[BOOT] starting exploit..."
                                     size:11 color:[UIColor colorWithWhite:0.65 alpha:1.0] bold:YES];
    self.statusLabel.numberOfLines = 0;
    [root addArrangedSubview:self.statusLabel];

    self.baseLabel = [self labelWithText:@"base: —    slide: —"
                                   size:10 color:dr_dim() bold:NO];
    self.baseLabel.numberOfLines = 0;
    [root addArrangedSubview:self.baseLabel];

    // The log now takes all remaining vertical space.
    self.logView = [[LogTextView alloc] initWithFrame:CGRectZero];
    self.logView.translatesAutoresizingMaskIntoConstraints = NO;
    self.logView.layer.cornerRadius = 8;
    self.logView.layer.borderWidth = 1;
    self.logView.layer.borderColor = dr_stroke().CGColor;
    self.logView.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    [self.logView.heightAnchor constraintGreaterThanOrEqualToConstant:240].active = YES;
    [self.logView setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisVertical];
    [self.logView setContentCompressionResistancePriority:1 forAxis:UILayoutConstraintAxisVertical];
    [root addArrangedSubview:self.logView];

    UILabel *hint = [self labelWithText:@"Live kernel log. Use the File Manager tab for files once access is ready."
                                  size:9 color:dr_dim() bold:NO];
    hint.numberOfLines = 0;
    [root addArrangedSubview:hint];
}

#pragma mark - Exploit state

- (void)refreshStatus {
    DRExploitManager *manager = [DRExploitManager shared];

    if (manager.ready) {
        self.statusLabel.text = manager.escalated
            ? @"[READY] kernel r/w • root + no sandbox"
            : @"[READY] full kernel r/w";
        self.statusLabel.textColor = dr_text();
        self.baseLabel.text = [NSString stringWithFormat:@"base: 0x%llx    slide: 0x%llx",
                               (unsigned long long)manager.kernelBase,
                               (unsigned long long)manager.kernelSlide];
    } else if (manager.running) {
        self.statusLabel.text = @"[BOOT] running darksword kernel exploit...";
        self.statusLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
        self.baseLabel.text = @"base: —    slide: —";
    } else {
        self.statusLabel.text = @"[FAIL] exploit did not complete";
        self.statusLabel.textColor = [UIColor colorWithWhite:0.60 alpha:1.0];
        self.baseLabel.text = @"base: —    slide: —";
    }
}

- (void)exploitStateChanged:(NSNotification *)notification {
    [self refreshStatus];
}

@end
