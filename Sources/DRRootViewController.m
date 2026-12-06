//
//  DRRootViewController.m
//  DiskR/W
//
//  Runs the darksword kernel exploit in-process and exposes a built-in
//  full kernel read/write panel once the exploit has completed.
//

#import "DRRootViewController.h"
#import "LogTextView.h"
#import "kexploit/kexploit_opa334.h"
#import "kexploit/krw.h"
#import "kexploit/offsets.h"
#import "utils/sandbox.h"

extern uint64_t g_kernel_base;
extern uint64_t g_kernel_slide;

static BOOL gKRWReady = NO;
static dispatch_queue_t gKRWQueue = NULL;

static UIColor *dr_green(void) { return [UIColor colorWithRed:0.36 green:1.00 blue:0.52 alpha:1.0]; }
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

- (void)viewDidLoad {
    [super viewDidLoad];

    self.view.backgroundColor = [UIColor colorWithRed:0.025 green:0.03 blue:0.04 alpha:1.0];
    log_init();

    if (gKRWQueue == NULL) {
        gKRWQueue = dispatch_queue_create("com.diskrw.krw", DISPATCH_QUEUE_SERIAL);
    }

    [self buildInterface];
    [self beginExploit];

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
    f.textColor = dr_green();
    f.tintColor = dr_green();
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

    UILabel *title = [self labelWithText:@"DiskR/W" size:27 color:dr_green() bold:YES];
    UILabel *subtitle = [self labelWithText:@"darksword kernel exploit • in-process kernel r/w"
                                      size:10 color:dr_dim() bold:NO];
    subtitle.numberOfLines = 0;
    [root addArrangedSubview:title];
    [root addArrangedSubview:subtitle];

    self.statusLabel = [self labelWithText:@"[BOOT] starting exploit..."
                                     size:11 color:[UIColor systemOrangeColor] bold:YES];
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

    [root addArrangedSubview:[self labelWithText:@"KERNEL R/W" size:11 color:dr_green() bold:YES]];

    self.addrField = [self fieldWithText:@"0xfffffff007004000" placeholder:@"kernel address (hex)"];
    UIButton *baseButton = [self buttonWithTitle:@"BASE" color:dr_green() action:@selector(onUseBase:)];
    [baseButton.widthAnchor constraintEqualToConstant:62].active = YES;
    [root addArrangedSubview:[self rowWithViews:@[
        [self rowLabel:@"ADDR"], self.addrField, baseButton
    ]]];

    self.lenField = [self fieldWithText:@"0x40" placeholder:@"length (hex)"];
    [self.lenField.widthAnchor constraintEqualToConstant:84].active = YES;
    UIButton *readButton = [self buttonWithTitle:@"READ" color:dr_green() action:@selector(onRead:)];
    UIButton *read64Button = [self buttonWithTitle:@"READ 64" color:dr_green() action:@selector(onRead64:)];
    [root addArrangedSubview:[self rowWithViews:@[
        [self rowLabel:@"LEN"], self.lenField, readButton, read64Button
    ]]];

    self.valueField = [self fieldWithText:@"0x0" placeholder:@"value (hex)"];
    UIButton *writeButton = [self buttonWithTitle:@"WRITE 64" color:[UIColor systemPinkColor]
                                           action:@selector(onWrite64:)];
    [writeButton.widthAnchor constraintEqualToConstant:96].active = YES;
    [root addArrangedSubview:[self rowWithViews:@[
        [self rowLabel:@"VALUE"], self.valueField, writeButton
    ]]];

    UIButton *sbxButton = [self buttonWithTitle:@"ESCAPE SANDBOX (kernel-only, no injection)"
                                         color:[UIColor systemYellowColor]
                                        action:@selector(onEscapeSandbox:)];
    [sbxButton.heightAnchor constraintEqualToConstant:34].active = YES;
    [root addArrangedSubview:sbxButton];

    UILabel *hint = [self labelWithText:@"Reads/writes require the exploit to finish. Use only on your own device."
                                  size:9 color:dr_dim() bold:NO];
    hint.numberOfLines = 0;
    [root addArrangedSubview:hint];
}

#pragma mark - Exploit

- (void)beginExploit {
    printf("[*] DiskR/W v1.0\n");
    printf("[*] target: %s / iOS %s\n",
           [[[UIDevice currentDevice] model] UTF8String],
           [[[UIDevice currentDevice] systemVersion] UTF8String]);
    printf("[*] running darksword kernel exploit...\n");

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int ret = kexploit_opa334();
        if (ret != 0) {
            printf("[-] kexploit_opa334 returned %d\n", ret);
            dispatch_async(dispatch_get_main_queue(), ^{
                self.statusLabel.text = @"[FAIL] exploit did not complete";
                self.statusLabel.textColor = [UIColor systemRedColor];
            });
            return;
        }

        printf("[+] kernel base : 0x%llx\n", (unsigned long long)g_kernel_base);
        printf("[+] kernel slide: 0x%llx\n", (unsigned long long)g_kernel_slide);
        printf("[+] full kernel read/write is now available\n");

        gKRWReady = YES;

        dispatch_async(dispatch_get_main_queue(), ^{
            self.statusLabel.text = @"[READY] full kernel r/w";
            self.statusLabel.textColor = dr_green();
            self.baseLabel.text = [NSString stringWithFormat:@"base: 0x%llx    slide: 0x%llx",
                                   (unsigned long long)g_kernel_base,
                                   (unsigned long long)g_kernel_slide];
            self.addrField.text = [NSString stringWithFormat:@"0x%llx",
                                   (unsigned long long)g_kernel_base];
        });
    });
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
    if (!gKRWReady) { printf("[-] kernel r/w not ready yet\n"); return; }

    uint64_t addr = dr_parse_hex(self.addrField.text, 0);
    uint64_t len = dr_parse_hex(self.lenField.text, 0x40);
    if (!is_kaddr_valid(addr)) {
        printf("[-] invalid kernel address 0x%llx\n", (unsigned long long)addr);
        return;
    }
    if (len == 0) len = 8;
    if (len > 0x1000) len = 0x1000;

    dispatch_async(gKRWQueue, ^{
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
    if (!gKRWReady) { printf("[-] kernel r/w not ready yet\n"); return; }

    uint64_t addr = dr_parse_hex(self.addrField.text, 0);
    if (!is_kaddr_valid(addr)) {
        printf("[-] invalid kernel address 0x%llx\n", (unsigned long long)addr);
        return;
    }

    dispatch_async(gKRWQueue, ^{
        uint64_t value = kread64(addr);
        printf("[R64] 0x%llx = 0x%016llx\n",
               (unsigned long long)addr, (unsigned long long)value);
    });
}

- (void)onWrite64:(UIButton *)sender {
    [self dismissKeyboard];
    if (!gKRWReady) { printf("[-] kernel r/w not ready yet\n"); return; }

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
        dispatch_async(gKRWQueue, ^{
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

- (void)onEscapeSandbox:(UIButton *)sender {
    if (!gKRWReady) { printf("[-] kernel r/w not ready yet\n"); return; }

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"Escape sandbox?"
                                            message:@"Patches the current process sandbox in the kernel (no SpringBoard injection). This grants / read-write access."
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Escape" style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *a) {
        dispatch_async(gKRWQueue, ^{
            printf("[*] patching sandbox extensions...\n");
            int r = patch_sandbox_ext();
            if (r == 0) printf("[+] sandbox escape OK (/ is read/write)\n");
            else        printf("[-] sandbox escape failed\n");
        });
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
