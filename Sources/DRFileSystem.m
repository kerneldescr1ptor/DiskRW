//
//  DRFileSystem.m
//  DiskR/W
//

#import "DRFileSystem.h"

static NSDictionary<NSString *, NSString *> *gAppNameCache = nil;

@implementation DRFileEntry

- (instancetype)initWithPath:(NSString *)path isDirectory:(BOOL)isDirectory {
    self = [super init];
    if (self) {
        _path = [path copy];
        _name = path.length > 1 ? [path lastPathComponent] : @"/";
        _displayName = [_name copy];
        _isDirectory = isDirectory;
    }
    return self;
}

@end

NSString *DRJoinPath(NSString *directory, NSString *name) {
    if (directory.length == 0) return name ?: @"";
    if (name.length == 0) return directory;
    if ([directory isEqualToString:@"/"]) {
        return [@"/" stringByAppendingString:name];
    }
    return [directory stringByAppendingPathComponent:name];
}

static NSDictionary<NSString *, NSString *> *DRBuildAppNameCache(void) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *roots = @[
        @"/private/var/containers/Bundle/Application",
        @"/var/containers/Bundle/Application"
    ];

    for (NSString *root in roots) {
        NSArray *containers = [fm contentsOfDirectoryAtPath:root error:NULL];
        if (containers.count == 0) continue;

        for (NSString *container in containers) {
            NSString *dir = [root stringByAppendingPathComponent:container];
            NSArray *contents = [fm contentsOfDirectoryAtPath:dir error:NULL];
            for (NSString *item in contents) {
                if (![item hasSuffix:@".app"]) continue;
                NSString *info = [[dir stringByAppendingPathComponent:item]
                                  stringByAppendingPathComponent:@"Info.plist"];
                NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:info];
                NSString *bundleID = plist[@"CFBundleIdentifier"];
                if (![bundleID isKindOfClass:[NSString class]] || bundleID.length == 0) continue;

                id name = plist[@"CFBundleDisplayName"]
                       ?: plist[@"CFBundleName"]
                       ?: plist[@"CFBundleExecutable"]
                       ?: bundleID;
                if ([name isKindOfClass:[NSString class]]) {
                    out[bundleID] = name;
                }
                break;
            }
        }

        if (out.count > 0) break;
    }

    return out;
}

static NSDictionary<NSString *, NSString *> *DRAppNameCache(void) {
    @synchronized ([DRFileEntry class]) {
        if (gAppNameCache == nil || gAppNameCache.count == 0) {
            gAppNameCache = DRBuildAppNameCache();
        }
        return gAppNameCache;
    }
}

void DRInvalidateAppNameCache(void) {
    @synchronized ([DRFileEntry class]) {
        gAppNameCache = nil;
    }
}

NSString *DRBundleIdentifierForContainer(NSString *containerPath) {
    NSString *meta = [containerPath stringByAppendingPathComponent:
                      @".com.apple.mobile_container_manager.metadata.plist"];
    NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:meta];
    id bundleID = plist[@"MCMMetadataIdentifier"];
    return [bundleID isKindOfClass:[NSString class]] ? bundleID : nil;
}

NSString *DRBundleAppDisplayName(NSString *containerPath) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *contents = [fm contentsOfDirectoryAtPath:containerPath error:NULL];
    for (NSString *item in contents) {
        if (![item hasSuffix:@".app"]) continue;
        NSString *info = [[containerPath stringByAppendingPathComponent:item]
                          stringByAppendingPathComponent:@"Info.plist"];
        NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:info];
        id name = plist[@"CFBundleDisplayName"]
               ?: plist[@"CFBundleName"]
               ?: plist[@"CFBundleExecutable"];
        return [name isKindOfClass:[NSString class]] ? name : nil;
    }
    return nil;
}

static BOOL DRPathIsContainerList(NSString *path, NSString *suffix) {
    return [path hasSuffix:suffix];
}

NSArray<DRFileEntry *> *DRListDirectory(NSString *directory, NSString **errorMessage) {
    if (errorMessage) *errorMessage = nil;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    NSArray *names = [fm contentsOfDirectoryAtPath:directory error:&error];
    if (names == nil) {
        if (errorMessage) {
            *errorMessage = error.localizedDescription ?: @"Unable to list directory.";
        }
        return @[];
    }

    BOOL isDataAppsDir = DRPathIsContainerList(directory, @"/containers/Data/Application");
    BOOL isBundleAppsDir = DRPathIsContainerList(directory, @"/containers/Bundle/Application");
    NSDictionary *appNames = (isDataAppsDir || isBundleAppsDir) ? DRAppNameCache() : nil;

    NSMutableArray<DRFileEntry *> *items = [NSMutableArray arrayWithCapacity:names.count];

    for (NSString *name in names) {
        NSString *full = DRJoinPath(directory, name);

        BOOL isDir = NO;
        if (![fm fileExistsAtPath:full isDirectory:&isDir]) continue;

        DRFileEntry *entry = [[DRFileEntry alloc] initWithPath:full isDirectory:isDir];
        entry.name = name;
        entry.displayName = name;

        NSDictionary *attrs = [fm attributesOfItemAtPath:full error:NULL];
        if (attrs) {
            entry.fileSize = [attrs[NSFileSize] unsignedLongLongValue];
            if ([attrs[NSFileType] isEqualToString:NSFileTypeSymbolicLink]) {
                entry.isSymlink = YES;
                entry.symlinkTarget = [fm destinationOfSymbolicLinkAtPath:full error:NULL];
            }
        }

        if (isDir) {
            if (isBundleAppsDir) {
                NSString *appName = DRBundleAppDisplayName(full);
                if (appName.length > 0) {
                    entry.displayName = appName;
                    entry.isApp = YES;
                    entry.appUDID = name;
                }
            } else if (isDataAppsDir) {
                NSString *bundleID = DRBundleIdentifierForContainer(full);
                NSString *appName = bundleID ? appNames[bundleID] : nil;
                if (appName.length > 0) {
                    entry.displayName = appName;
                    entry.isApp = YES;
                    entry.appUDID = name;
                }
            }
        }

        [items addObject:entry];
    }

    return items;
}

NSString *DRUniqueDestinationPath(NSString *basePath) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:basePath]) return basePath;

    NSString *dir = [basePath stringByDeletingLastPathComponent];
    NSString *file = [basePath lastPathComponent];
    NSString *ext = [basePath pathExtension];
    NSString *stem = ext.length > 0 ? [basePath stringByDeletingPathExtension] : nil;
    if (stem) stem = [stem lastPathComponent];

    NSInteger i = 1;
    while (YES) {
        NSString *suffix = (i == 1) ? @" copy" : [NSString stringWithFormat:@" copy %ld", (long)i];
        NSString *candidateName;
        if (ext.length > 0) {
            candidateName = [NSString stringWithFormat:@"%@%@.%@", stem, suffix, ext];
        } else {
            candidateName = [NSString stringWithFormat:@"%@%@", file, suffix];
        }
        NSString *candidate = [dir stringByAppendingPathComponent:candidateName];
        if (![fm fileExistsAtPath:candidate]) return candidate;
        i++;
    }
}

BOOL DRIsTextData(NSData *data) {
    if (data.length == 0) return YES;

    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (text == nil && data.length >= 2) {
        const unsigned char *b = data.bytes;
        if ((b[0] == 0xFF && b[1] == 0xFE) || (b[0] == 0xFE && b[1] == 0xFF)) {
            text = [[NSString alloc] initWithData:data encoding:NSUTF16StringEncoding];
        }
    }
    if (text == nil) return NO;

    NSUInteger total = text.length;
    if (total == 0) return YES;

    NSUInteger bad = 0;
    for (NSUInteger i = 0; i < total; i++) {
        unichar c = [text characterAtIndex:i];
        if (c == '\t' || c == '\n' || c == '\r') continue;
        if (c < 0x20) { bad++; continue; }
        if (c >= 0x7F && c <= 0x9F) { bad++; continue; }
    }

    return ((double)bad / (double)total) < 0.01;
}

NSString *DRHexDump(NSData *data, NSUInteger maxBytes) {
    NSUInteger limit = MIN(data.length, maxBytes);
    const unsigned char *bytes = data.bytes;

    NSMutableString *out = [NSMutableString stringWithFormat:
                            @"Binary data (%lu bytes). Showing first %lu bytes:\n\n",
                            (unsigned long)data.length, (unsigned long)limit];

    for (NSUInteger off = 0; off < limit; off += 16) {
        NSMutableString *hex = [NSMutableString string];
        NSMutableString *ascii = [NSMutableString string];

        for (NSUInteger i = 0; i < 16; i++) {
            if (off + i < limit) {
                unsigned char c = bytes[off + i];
                [hex appendFormat:@"%02X ", c];
                [ascii appendFormat:@"%c", (c >= 0x20 && c < 0x7F) ? c : '.'];
            } else {
                [hex appendString:@"   "];
                [ascii appendString:@" "];
            }
        }

        [out appendFormat:@"%08lX  %@ %@\n",
         (unsigned long)off, hex, ascii];
    }

    return out;
}

NSString *DRHumanSize(unsigned long long bytes) {
    return [NSByteCountFormatter stringFromByteCount:(long long)bytes
                                          countStyle:NSByteCountFormatterCountStyleFile];
}

NSString *DRPosixPermissions(unsigned short mode) {
    return [NSString stringWithFormat:@"%04o", mode & 07777];
}

NSString *DRSymbolicPermissions(unsigned short mode) {
    char buf[11];
    buf[0] = '-';
    buf[1] = (mode & 0400) ? 'r' : '-';
    buf[2] = (mode & 0200) ? 'w' : '-';
    buf[3] = (mode & 0100) ? 'x' : '-';
    buf[4] = (mode & 0040) ? 'r' : '-';
    buf[5] = (mode & 0020) ? 'w' : '-';
    buf[6] = (mode & 0010) ? 'x' : '-';
    buf[7] = (mode & 0004) ? 'r' : '-';
    buf[8] = (mode & 0002) ? 'w' : '-';
    buf[9] = (mode & 0001) ? 'x' : '-';
    buf[10] = '\0';
    return [NSString stringWithUTF8String:buf];
}

NSString *DRFileIconName(NSString *path, BOOL isDirectory) {
    if (isDirectory) return @"folder.fill";

    static NSDictionary *icons = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        icons = @{
            @"png": @"photo", @"jpg": @"photo", @"jpeg": @"photo",
            @"gif": @"photo", @"heic": @"photo", @"heif": @"photo",
            @"webp": @"photo", @"bmp": @"photo", @"tif": @"photo", @"tiff": @"photo",
            @"mp4": @"film", @"mov": @"film", @"m4v": @"film", @"avi": @"film", @"mkv": @"film",
            @"mp3": @"music.note", @"m4a": @"music.note", @"wav": @"music.note",
            @"caf": @"music.note", @"aac": @"music.note", @"flac": @"music.note",
            @"zip": @"archivebox", @"gz": @"archivebox", @"tar": @"archivebox",
            @"xz": @"archivebox", @"7z": @"archivebox", @"rar": @"archivebox",
            @"deb": @"shippingbox", @"ipa": @"shippingbox",
            @"plist": @"list.bullet.rectangle",
            @"strings": @"text.alignleft", @"json": @"curlybraces",
            @"m": @"chevron.left.forwardslash.chevron.right",
            @"mm": @"chevron.left.forwardslash.chevron.right",
            @"h": @"chevron.left.forwardslash.chevron.right",
            @"c": @"chevron.left.forwardslash.chevron.right",
            @"cpp": @"chevron.left.forwardslash.chevron.right",
            @"swift": @"chevron.left.forwardslash.chevron.right",
            @"sh": @"terminal", @"txt": @"doc.text", @"log": @"doc.text",
            @"md": @"doc.text", @"html": @"doc.text", @"xml": @"doc.text",
            @"dylib": @"gearshape.2", @"framework": @"gearshape.2"
        };
    });

    NSString *ext = [path pathExtension].lowercaseString;
    return icons[ext] ?: @"doc";
}

BOOL DRClearImmutable(NSString *path) {
    NSError *error = nil;
    BOOL ok = [[NSFileManager defaultManager] setAttributes:@{NSFileImmutable: @NO}
                                                   ofItemAtPath:path
                                                          error:&error];
    return ok;
}

@implementation DRFileClipboard

+ (instancetype)shared {
    static DRFileClipboard *clipboard = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        clipboard = [[DRFileClipboard alloc] init];
    });
    return clipboard;
}

- (BOOL)hasItem {
    return self.path.length > 0;
}

- (void)clear {
    self.path = nil;
    self.name = nil;
    self.isDirectory = NO;
}

@end
