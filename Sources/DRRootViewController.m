//
//  DRRootViewController.m
//  DiskR/W
//
//  Runs the darksword kernel exploit in-process and exposes a built-in
//  full kernel read/write panel once the exploit has completed.
//

#import "DRRootViewController.h"
#import "DRExploitManager.h"
#import "LogTextView.h"
#import "kexploit/kexploit_opa334.h"
#import "kexploit/krw.h"
#import "kexploit/offsets.h"

#include <unistd.h>

extern uint64_t g_kernel_base;
extern uint64_t g_kernel_slide;

static UIColor *dr_text(void)  { return [UIColor whiteColor]; }
static UIColor *dr_dim(void)   { return [UIColor colorWithWhite:0.55 alpha:1.0]; }
static UIColor *dr_panel(void) { return [UIColor colorWithWhite:0.09 alpha:1.0]; }
static UIColor *dr_stroke(void){ return [UIColor colorWithWhite:0.22 alpha:1.0]; }

static uint64_t dr_parse_hex(NSString *text, uint64_t fallback) {
    if (text.length == 0) return fallback;
    const char *s = text.UTF8String;
    while (*s == ' ' || *s == '\t') s++;
    char *end = NULL;
    unsigned long long v = strtoull(s, &end, 16);
    if (end == s) return fallback;
    return (uint64_t)v;
}

static void dr_dump(const uint8_t *buf, uint64_t addr, uint64_t len) {
    for (uint64_t off = 0; off < len; off += 16) {
        char line[256];
        int p = 0;
        p += snprintf(line + p, sizeof(line) - p, "0x%016llx  ",
                      (unsigned long long)(addr + off));
        for (int i = 0; i < 16; i++) {
            if (off + (uint64_t)i < len)
                p += snprintf(line + p, sizeof(line) - p, "%02X ", buf[off + i]);
            else
                p += snprintf(line + p, sizeof(line) - p, "   ");
            if (p >= (int)sizeof(line)) p = (int)sizeof(line) - 1;
        }
        p += snprintf(line + p, sizeof(line) - p, " |");
        for (int i = 0; i < 16 && off + (uint64_t)i < len; i++) {
            uint8_t c = buf[off + i];
            p += snprintf(line + p, sizeof(line) - p, "%c",
                          (c >= 0x20 && c < 0x7f) ? c : '.');
            if (p >= (int)sizeof(line)) p = (int)sizeof(line) - 1;
        }
        snprintf(line + p, sizeof(line) - p, "|\n");
        log_write(line);
    }
}

@interface DRRootViewController () <UITextFieldDelegate>
@property (nonatomic, strong) LogTextView *logView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *baseLabel;
@property (nonatomic, strong) UITextField *addrField;
@property (nonatomic, strong) UITextField *lenField;
@property (nonatomic, strong) UITextField *valueField;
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

    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    tap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:tap];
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

- (UITextField *)fieldWithText:(NSString *)text placeholder:(NSString *)placeholder {
    UITextField *f = [[UITextField alloc] init];
    f.text = text;
    f.placeholder = placeholder;
    f.textColor = dr_text();
    f.tintColor = dr_text();
    f.backgroundColor = dr_panel();
    f.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    f.borderStyle = UITextBorderStyleNone;
    f.layer.cornerRadius = 6;
    f.layer.borderWidth = 1;
    f.layer.borderColor = dr_stroke().CGColor;
    f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    f.spellCheckingType = UITextSpellCheckingTypeNo;
    f.keyboardType = UIKeyboardTypeASCIICapable;
    f.returnKeyType = UIReturnKeyDone;
    f.clearButtonMode = UITextFieldViewModeWhileEditing;
    f.delegate = self;
    UIView *pad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 1)];
    f.leftView = pad;
    f.leftViewMode = UITextFieldViewModeAlways;
    [f.heightAnchor constraintEqualToConstant:34].active = YES;
    return f;
}

- (UIButton *)buttonWithTitle:(NSString *)title color:(UIColor *)color action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:color forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightSemibold];
    b.backgroundColor = dr_panel();
    b.layer.cornerRadius = 6;
    b.layer.borderWidth = 1;
    b.layer.borderColor = [color colorWithAlphaComponent:0.45].CGColor;
    b.contentEdgeInsets = UIEdgeInsetsMake(8, 10, 8, 10);
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [b.heightAnchor constraintEqualToConstant:36].active = YES;
    return b;
}

- (UIStackView *)rowWithViews:(NSArray<UIView *> *)views {
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:views];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 8;
    row.alignment = UIStackViewAlignmentCenter;
    return row;
}

- (UILabel *)rowLabel:(NSString *)text {
    UILabel *l = [self labelWithText:text size:11 color:dr_dim() bold:YES];
    [l.widthAnchor constraintEqualToConstant:48].active = YES;
    return l;
}

- (void)buildInterface {
    UIStackView *root = [[UIStackView alloc] init];
    root.axis = UILayoutConstraintAxisVertical;
    root.spacing = 9;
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
    UILabel *subtitle = [self labelWithText:@"darksword kernel exploit • in-process kernel r/w"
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

    self.logView = [[LogTextView alloc] initWithFrame:CGRectZero];
    self.logView.translatesAutoresizingMaskIntoConstraints = NO;
    self.logView.layer.cornerRadius = 8;
    self.logView.layer.borderWidth = 1;
    self.logView.layer.borderColor = dr_stroke().CGColor;
    self.logView.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    [self.logView.heightAnchor constraintGreaterThanOrEqualToConstant:150].active = YES;
    [self.logView setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisVertical];
    [root addArrangedSubview:self.logView];

    [root addArrangedSubview:[self labelWithText:@"KERNEL R/W" size:11 color:dr_text() bold:YES]];

    self.addrField = [self fieldWithText:@"0xfffffff007004000" placeholder:@"kernel address (hex)"];
    UIButton *baseButton = [self buttonWithTitle:@"BASE" color:dr_text() action:@selector(onUseBase:)];
    [baseButton.widthAnchor constraintEqualToConstant:62].active = YES;
    [root addArrangedSubview:[self rowWithViews:@[
        [self rowLabel:@"ADDR"], self.addrField, baseButton
    ]]];

    self.lenField = [self fieldWithText:@"0x40" placeholder:@"length (hex)"];
    [self.lenField.widthAnchor constraintEqualToConstant:84].active = YES;
    UIButton *readButton = [self buttonWithTitle:@"READ" color:dr_text() action:@selector(onRead:)];
    UIButton *read64Button = [self buttonWithTitle:@"READ 64" color:dr_text() action:@selector(onRead64:)];
    [root addArrangedSubview:[self rowWithViews:@[
        [self rowLabel:@"LEN"], self.lenField, readButton, read64Button
    ]]];

    self.valueField = [self fieldWithText:@"0x0" placeholder:@"value (hex)"];
    UIButton *writeButton = [self buttonWithTitle:@"WRITE 64" color:dr_text()
                                           action:@selector(onWrite64:)];
    [writeButton.widthAnchor constraintEqualToConstant:96].active = YES;
    [root addArrangedSubview:[self rowWithViews:@[
        [self rowLabel:@"VALUE"], self.valueField, writeButton
    ]]];

    UIButton *sbxButton = [self buttonWithTitle:@"ENABLE ROOT + FILESYSTEM ACCESS (ucred + sandbox)"
                                         color:dr_text()
                                        action:@selector(onEscalate:)];
    [sbxButton.heightAnchor constraintEqualToConstant:34].active = YES;
    [root addArrangedSubview:sbxButton];

    UILabel *hint = [self labelWithText:@"Reads/writes require the exploit to finish. Use only on your own device."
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
        if (self.addrField.text.length == 0 || [self.addrField.text isEqualToString:@"0x0"]) {
            self.addrField.text = [NSString stringWithFormat:@"0x%llx",
                                   (unsigned long long)manager.kernelBase];
        }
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

#pragma mark - Actions

- (void)onUseBase:(UIButton *)sender {
    if (g_kernel_base == 0) {
        printf("[-] kernel base is not known yet\n");
        return;
    }
    self.addrField.text = [NSString stringWithFormat:@"0x%llx", (unsigned long long)g_kernel_base];
    printf("[i] address set to kernel base 0x%llx\n", (unsigned long long)g_kernel_base);
}

- (void)onRead:(UIButton *)sender {
    [self dismissKeyboard];
    if (![DRExploitManager shared].ready) { printf("[-] kernel r/w not ready yet\n"); return; }

    uint64_t addr = dr_parse_hex(self.addrField.text, 0);
    uint64_t len = dr_parse_hex(self.lenField.text, 0x40);
    if (!is_kaddr_valid(addr)) {
        printf("[-] invalid kernel address 0x%llx\n", (unsigned long long)addr);
        return;
    }
    if (len == 0) len = 8;
    if (len > 0x1000) len = 0x1000;

    dispatch_async([DRExploitManager shared].krwQueue, ^{
        printf("[R] 0x%llx len=0x%llx\n",
               (unsigned long long)addr, (unsigned long long)len);
        uint8_t *buf = malloc((size_t)len);
        if (!buf) { printf("[-] out of memory\n"); return; }
        kreadbuf(addr, buf, len);
        dr_dump(buf, addr, len);
        free(buf);
    });
}

- (void)onRead64:(UIButton *)sender {
    [self dismissKeyboard];
    if (![DRExploitManager shared].ready) { printf("[-] kernel r/w not ready yet\n"); return; }

    uint64_t addr = dr_parse_hex(self.addrField.text, 0);
    if (!is_kaddr_valid(addr)) {
        printf("[-] invalid kernel address 0x%llx\n", (unsigned long long)addr);
        return;
    }

    dispatch_async([DRExploitManager shared].krwQueue, ^{
        uint64_t value = kread64(addr);
        printf("[R64] 0x%llx = 0x%016llx\n",
               (unsigned long long)addr, (unsigned long long)value);
    });
}

- (void)onWrite64:(UIButton *)sender {
    [self dismissKeyboard];
    if (![DRExploitManager shared].ready) { printf("[-] kernel r/w not ready yet\n"); return; }

    uint64_t addr = dr_parse_hex(self.addrField.text, 0);
    uint64_t value = dr_parse_hex(self.valueField.text, 0);
    if (!is_kaddr_valid(addr)) {
        printf("[-] invalid kernel address 0x%llx\n", (unsigned long long)addr);
        return;
    }

    uint64_t confirmAddr = addr;
    uint64_t confirmValue = value;

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"Write kernel memory?"
                                            message:[NSString stringWithFormat:
                                                     @"0x%llx = 0x%016llx\nA wrong write can panic the device.",
                                                     (unsigned long long)confirmAddr,
                                                     (unsigned long long)confirmValue]
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Write" style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *a) {
        dispatch_async([DRExploitManager shared].krwQueue, ^{
            uint64_t before = kread64(confirmAddr);
            kwrite64(confirmAddr, confirmValue);
            uint64_t after = kread64(confirmAddr);
            printf("[W] 0x%llx: 0x%016llx -> 0x%016llx\n",
                   (unsigned long long)confirmAddr,
                   (unsigned long long)before,
                   (unsigned long long)after);
            if (after != confirmValue)
                printf("[!] readback mismatch (write may have been rejected)\n");
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)onEscalate:(UIButton *)sender {
    DRExploitManager *manager = [DRExploitManager shared];
    if (!manager.ready) { printf("[-] kernel r/w not ready yet\n"); return; }

    if (manager.escalated) {
        printf("[i] already uid=%d, sandbox=%@\n", getuid(),
               manager.sandboxEscaped ? @"escaped" : @"active");
        return;
    }

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"Enable filesystem access?"
                                            message:@"Patches the current process credential to uid 0 and removes the sandbox in the kernel (no SpringBoard injection). The Files tab can then browse /."
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Enable" style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *a) {
        [manager escalateWithCompletion:^(BOOL ok, NSString *status) {
            if (ok) printf("[+] filesystem access enabled (%s)\n", status ? status.UTF8String : "");
            else    printf("[-] filesystem access failed (%s)\n", status ? status.UTF8String : "");
        }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Keyboard

- (void)dismissKeyboard {
    [self.view endEditing:YES];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

@end
