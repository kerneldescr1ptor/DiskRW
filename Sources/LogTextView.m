//
//  LogTextView.m
//  darksword-kexploit-fun
//
//  Created by seo on 4/7/26.
//

#import "LogTextView.h"
#include <pthread.h>
#include <string.h>
#include <stdio.h>
#include <limits.h>

// The old 50000 x 2560 buffer reserved 128 MB of BSS inside an app that is
// simultaneously mapping gigabytes of wired pages for the kernel exploit. iOS
// jetsam kills the process long before that buffer is useful, which looks like
// "the app closes by itself". 4 MB is more than enough for a full exploit log.
#define LOG_MAX_LINES   4096
#define LOG_TRIM_TO     2048
#define LOG_LINE_SIZE   1024

static char            log_buf[LOG_MAX_LINES][LOG_LINE_SIZE];
static int             log_count = 0;
static int             log_dirty = 0;
static pthread_mutex_t log_mutex;
static volatile int    log_mutex_ready = 0;

// Mirror the log into Documents/last_run.log and flush every line. If the
// exploit panics the kernel or the app is killed, the last visible line is
// still on disk and can be inspected after the restart.
static FILE *log_file = NULL;
static char  log_file_path[PATH_MAX];

static void log_file_open(void) {
    if (log_file) return;

    NSString *docs = NSSearchPathForDirectoriesInDomains(
        NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (docs.length == 0) return;

    NSString *path = [docs stringByAppendingPathComponent:@"last_run.log"];
    NSString *prev = [docs stringByAppendingPathComponent:@"previous_run.log"];

    // Preserve the log of the previous launch. If the app was killed during
    // the exploit, previous_run.log still contains the last lines it reached.
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:path]) {
        [fm removeItemAtPath:prev error:NULL];
        [fm moveItemAtPath:path toPath:prev error:NULL];
    }

    strlcpy(log_file_path, path.fileSystemRepresentation, sizeof(log_file_path));
    log_file = fopen(log_file_path, "w");
}

static void log_mutex_setup(void) {
    if (!log_mutex_ready) {
        pthread_mutex_init(&log_mutex, NULL);
        log_mutex_ready = 1;
    }
}

void log_init(void) {
    log_mutex_setup();
    pthread_mutex_lock(&log_mutex);
    log_count = 0;
    log_dirty = 0;
    if (log_file) {
        fclose(log_file);
        log_file = NULL;
    }
    log_file_open();
    if (log_file) {
        fputs("=== DiskR/W session start ===\n", log_file);
        fflush(log_file);
    }
    pthread_mutex_unlock(&log_mutex);
}

static char line_buf[LOG_LINE_SIZE];
static int  line_pos = 0;
void log_write(const char *msg) {
    log_mutex_setup();
    pthread_mutex_lock(&log_mutex);
    
    while (*msg) {
        if (*msg == '\n') {
            line_buf[line_pos] = '\0';
            
            if (log_count >= LOG_MAX_LINES) {
                memmove(log_buf[0], log_buf[LOG_MAX_LINES - LOG_TRIM_TO], LOG_TRIM_TO * LOG_LINE_SIZE);
                log_count = LOG_TRIM_TO;
            }
            strlcpy(log_buf[log_count], line_buf, LOG_LINE_SIZE);
            log_count++;
            log_dirty = 1;
            line_pos = 0;

            if (log_file) {
                fputs(line_buf, log_file);
                fputc('\n', log_file);
                fflush(log_file);
            }
        } else {
            if (line_pos < LOG_LINE_SIZE - 1) {
                line_buf[line_pos++] = *msg;
            }
        }
        msg++;
    }
    
    pthread_mutex_unlock(&log_mutex);
}

static NSString *log_snapshot(void) {
    pthread_mutex_lock(&log_mutex);
    if (!log_dirty) {
        pthread_mutex_unlock(&log_mutex);
        return nil;
    }
    log_dirty = 0;
    NSMutableString *s = [[NSMutableString alloc] initWithCapacity:log_count * 80];
    for (int i = 0; i < log_count; i++) {
        [s appendFormat:@"%s\n", log_buf[i]];
    }
    pthread_mutex_unlock(&log_mutex);
    return s;
}

@interface LogTextView ()
@property (nonatomic, strong) CADisplayLink *displayLink;
@end

@implementation LogTextView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) [self setup];
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super initWithCoder:coder];
    if (self) [self setup];
    return self;
}

- (void)setup {
    self.editable = NO;
    self.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.backgroundColor = UIColor.blackColor;
    self.textColor = UIColor.greenColor;
    
    _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
    _displayLink.preferredFramesPerSecond = 60;
    [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)tick {
    NSString *snap = log_snapshot();
    if (!snap) return;
    self.text = snap;
    [self scrollRangeToVisible:NSMakeRange(snap.length, 0)];
}

- (void)removeFromSuperview {
    [_displayLink invalidate];
    _displayLink = nil;
    [super removeFromSuperview];
}

@end
