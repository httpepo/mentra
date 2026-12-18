// Streams the system Now Playing state as JSON lines on stdout.
// mediaremoted answers Now Playing queries only from processes it trusts, and Mentra is not one of them,
// so /usr/bin/perl hosts this framework: Mentra/Features/NowPlaying/mentra-nowplaying.pl loads it and calls
// mentra_bridge_stream, which never returns. Each line is one JSON object:
//
//   title, artist, album      strings, absent when unknown
//   duration, elapsedTime     seconds, absent when unknown
//   timestamp                 system uptime in seconds (NSProcessInfo.systemUptime) at which elapsedTime held
//   playbackRate              1 while playing at normal speed
//   playing                   whether the source app is playing
//   bundleIdentifier, pid     the source app
//   artworkData               base64, with artworkMimeType
//
// A line without a title means nothing is playing. Identical consecutive lines are suppressed.

#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <errno.h>
#import <math.h>
#import <unistd.h>

typedef void (*MRGetInfoFunction)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*MRGetIsPlayingFunction)(dispatch_queue_t, void (^)(Boolean));
typedef void (*MRGetPIDFunction)(dispatch_queue_t, void (^)(int));
typedef void (*MRGetClientFunction)(dispatch_queue_t, void (^)(id));
typedef CFStringRef (*MRClientStringFunction)(id);
typedef void (*MRRegisterFunction)(dispatch_queue_t);

static void *mediaRemoteSymbol(const char *name) {
    static void *framework;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        framework = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    });
    void *pointer = framework ? dlsym(framework, name) : NULL;
    if (!pointer) {
        fprintf(stderr, "MentraBridge: MediaRemote has no %s\n", name);
        exit(2);
    }
    return pointer;
}

static NSString *mediaRemoteString(const char *name) {
    return (__bridge NSString *)*(CFStringRef *)mediaRemoteSymbol(name);
}

static id typedValue(NSDictionary *info, const char *key, Class type) {
    id value = info[mediaRemoteString(key)];
    return [value isKindOfClass:type] ? value : nil;
}

static NSNumber *finiteNumber(NSDictionary *info, const char *key) {
    NSNumber *number = typedValue(info, key, [NSNumber class]);
    return number && isfinite(number.doubleValue) ? number : nil;
}

#pragma mark Output

static void writeLine(NSString *line) {
    static NSString *lastLine;
    if ([line isEqualToString:lastLine]) return;
    lastLine = line;
    NSData *data = [[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
    const uint8_t *bytes = data.bytes;
    size_t left = data.length;
    while (left > 0) {
        ssize_t written = write(STDOUT_FILENO, bytes, left);
        if (written < 0) {
            if (errno == EINTR) continue;
            exit(0);
        }
        bytes += written;
        left -= (size_t)written;
    }
}

static NSString *jsonLine(NSDictionary *info, BOOL playing, int pid, NSString *bundleIdentifier) {
    NSMutableDictionary *line = [NSMutableDictionary dictionary];
    line[@"playing"] = @(playing);
    line[@"pid"] = @(pid);
    line[@"bundleIdentifier"] = bundleIdentifier;

    NSString *title = typedValue(info, "kMRMediaRemoteNowPlayingInfoTitle", [NSString class]);
    if (title.length > 0) {
        line[@"title"] = title;
        line[@"artist"] = typedValue(info, "kMRMediaRemoteNowPlayingInfoArtist", [NSString class]);
        line[@"album"] = typedValue(info, "kMRMediaRemoteNowPlayingInfoAlbum", [NSString class]);
        line[@"duration"] = finiteNumber(info, "kMRMediaRemoteNowPlayingInfoDuration");
        line[@"playbackRate"] = finiteNumber(info, "kMRMediaRemoteNowPlayingInfoPlaybackRate");

        NSNumber *elapsed = finiteNumber(info, "kMRMediaRemoteNowPlayingInfoElapsedTime");
        if (elapsed) {
            // MediaRemote stamps the elapsed time with a wall-clock date. Carry it as uptime, which no clock
            // adjustment moves; rounding to a millisecond keeps repeated reads of one state identical.
            NSDate *stamp = typedValue(info, "kMRMediaRemoteNowPlayingInfoTimestamp", [NSDate class]);
            NSTimeInterval uptime = NSProcessInfo.processInfo.systemUptime + (stamp ? stamp.timeIntervalSinceNow : 0);
            line[@"elapsedTime"] = elapsed;
            line[@"timestamp"] = @(round(uptime * 1000) / 1000);
        }

        NSData *artwork = typedValue(info, "kMRMediaRemoteNowPlayingInfoArtworkData", [NSData class]);
        if (artwork.length > 0) {
            line[@"artworkData"] = [artwork base64EncodedStringWithOptions:0];
            line[@"artworkMimeType"] = typedValue(info, "kMRMediaRemoteNowPlayingInfoArtworkMIMEType", [NSString class]);
        }
    }

    NSData *json = [NSJSONSerialization dataWithJSONObject:line
                                                   options:NSJSONWritingSortedKeys | NSJSONWritingWithoutEscapingSlashes
                                                     error:nil];
    return [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
}

#pragma mark Fetching

/// Reads everything a line needs with four MediaRemote calls and hands back the line on the main queue.
static void readNowPlaying(void (^completion)(NSString *line, BOOL hasTitle)) {
    static MRGetInfoFunction getInfo;
    static MRGetIsPlayingFunction getIsPlaying;
    static MRGetPIDFunction getPID;
    static MRGetClientFunction getClient;
    static MRClientStringFunction clientBundle;
    static MRClientStringFunction clientParentBundle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        getInfo = (MRGetInfoFunction)mediaRemoteSymbol("MRMediaRemoteGetNowPlayingInfo");
        getIsPlaying = (MRGetIsPlayingFunction)mediaRemoteSymbol("MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        getPID = (MRGetPIDFunction)mediaRemoteSymbol("MRMediaRemoteGetNowPlayingApplicationPID");
        getClient = (MRGetClientFunction)mediaRemoteSymbol("MRMediaRemoteGetNowPlayingClient");
        clientBundle = (MRClientStringFunction)mediaRemoteSymbol("MRNowPlayingClientGetBundleIdentifier");
        clientParentBundle = (MRClientStringFunction)mediaRemoteSymbol("MRNowPlayingClientGetParentAppBundleIdentifier");
    });

    dispatch_queue_t main = dispatch_get_main_queue();
    dispatch_group_t group = dispatch_group_create();
    __block NSDictionary *info = nil;
    __block BOOL playing = NO;
    __block int pid = 0;
    __block NSString *bundleIdentifier = nil;

    dispatch_group_enter(group);
    getInfo(main, ^(CFDictionaryRef dictionary) {
        info = [(__bridge NSDictionary *)dictionary copy];
        dispatch_group_leave(group);
    });
    dispatch_group_enter(group);
    getIsPlaying(main, ^(Boolean isPlaying) {
        playing = isPlaying;
        dispatch_group_leave(group);
    });
    dispatch_group_enter(group);
    getPID(main, ^(int processIdentifier) {
        pid = processIdentifier;
        dispatch_group_leave(group);
    });
    dispatch_group_enter(group);
    getClient(main, ^(id client) {
        if (client) {
            // Web pages play through a helper process; the parent is the browser the user knows.
            NSString *parent = (__bridge NSString *)clientParentBundle(client);
            bundleIdentifier = parent.length > 0 ? parent : (__bridge NSString *)clientBundle(client);
        }
        dispatch_group_leave(group);
    });

    dispatch_group_notify(group, main, ^{
        NSString *title = typedValue(info, "kMRMediaRemoteNowPlayingInfoTitle", [NSString class]);
        completion(jsonLine(info, playing, pid, bundleIdentifier), title.length > 0);
    });
}

static BOOL isReading;
static BOOL readAgain;
static int titleRetriesLeft;

/// Reads and writes one line. Requests that arrive during a read are folded into one more read after it,
/// so a burst of notifications costs two reads, not one per notification.
static void refresh(void) {
    if (isReading) {
        readAgain = YES;
        return;
    }
    isReading = YES;
    readNowPlaying(^(NSString *line, BOOL hasTitle) {
        writeLine(line);
        isReading = NO;
        if (readAgain) {
            readAgain = NO;
            refresh();
        } else if (!hasTitle && titleRetriesLeft > 0) {
            // Right after launch or an app switch MediaRemote can answer before the app has published its
            // track. Look again a few times over the next seconds.
            titleRetriesLeft -= 1;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                refresh();
            });
        }
    });
}

static void exitWithParent(void) {
    static dispatch_source_t source;
    pid_t parent = getppid();
    source = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)parent, DISPATCH_PROC_EXIT, dispatch_get_main_queue());
    dispatch_source_set_event_handler(source, ^{ exit(0); });
    dispatch_resume(source);
    if (getppid() != parent) exit(0);
}

#pragma mark Entry point

/// Called by perl as an XSUB, so it receives the interpreter and the CV, which it ignores. Never returns.
__attribute__((visibility("default")))
void mentra_bridge_stream(void *interpreter, void *cv) {
    exitWithParent();
    ((MRRegisterFunction)mediaRemoteSymbol("MRMediaRemoteRegisterForNowPlayingNotifications"))(dispatch_get_main_queue());

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[mediaRemoteString("kMRMediaRemoteNowPlayingInfoDidChangeNotification"),
                             mediaRemoteString("kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification")]) {
        [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            refresh();
        }];
    }
    [center addObserverForName:mediaRemoteString("kMRMediaRemoteNowPlayingApplicationDidChangeNotification")
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        titleRetriesLeft = 6;
        refresh();
    }];

    titleRetriesLeft = 6;
    refresh();
    CFRunLoopRun();
    exit(0);
}
