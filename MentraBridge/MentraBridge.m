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
//   contentItemID             the song's item in the app's playback queue
//   inTransition              true while the app moves from the song to the next one (a mix or a silence trim)
//   audioFormat               {codec, sampleRate, bitDepth, spatialized, multiChannel, tier} of the song as it
//                             plays, with codec as the FourCC's text, such as "alac" or "qaac"
//   transition                {start, end, style}: when the app mixes the song into the next one, in seconds
//                             into the song
//   queueAbilities            which of "play", "remove" and "reorder" the app accepts for its queue
//   queue                     up to 12 songs after this one, in play order, each {id, title, artist, album,
//                             duration, artworkData} with the artwork as base64 JPEG of about 96 px
//
// A line without a title means nothing is playing. An app that accepts none of the three queue commands gets no
// queueAbilities, queue, audioFormat or transition, which all come from its playback queue. Identical consecutive
// lines are suppressed.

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
typedef void (*MRSetWantsNotificationsFunction)(Boolean);
typedef void (*MRGetSupportedCommandsFunction)(dispatch_queue_t, void (^)(CFArrayRef));
typedef uint32_t (*MRCommandInfoGetCommandFunction)(id);
typedef Boolean (*MRCommandInfoGetEnabledFunction)(id);
typedef CFDictionaryRef (*MRCommandInfoCopyOptionsFunction)(id);
typedef CFTypeRef (*MRCreateQueueRequestFunction)(long, long);
typedef void (*MRQueueRequestSetFlagFunction)(id, Boolean);
typedef void (*MRRequestQueueFunction)(id, id, id, dispatch_queue_t, void (^)(id, id));
typedef CFArrayRef (*MRQueueCopyItemsFunction)(id);
typedef CFStringRef (*MRItemGetIdentifierFunction)(id);
typedef CFDictionaryRef (*MRItemCopyInfoFunction)(id);
typedef CFDataRef (*MRItemGetArtworkFunction)(id);

/// The most songs after the current one that a line lists.
static const long upNextLimit = 12;

static const uint32_t changeRepeatModeCommand = 25;
static const uint32_t changeShuffleModeCommand = 26;
enum { repeatOff = 1, repeatOne, repeatAll };
enum { shuffleOff = 1, shuffleAlbums, shuffleSongs };

/// A MediaRemote symbol, or NULL when this macOS lacks it.
static void *optionalMediaRemoteSymbol(const char *name) {
    static void *framework;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        framework = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    });
    return framework ? dlsym(framework, name) : NULL;
}

/// A MediaRemote symbol the bridge cannot work without. Exits when this macOS lacks it.
static void *mediaRemoteSymbol(const char *name) {
    void *pointer = optionalMediaRemoteSymbol(name);
    if (!pointer) {
        fprintf(stderr, "MentraBridge: MediaRemote has no %s\n", name);
        exit(2);
    }
    return pointer;
}

static NSString *mediaRemoteString(const char *name) {
    return (__bridge NSString *)*(CFStringRef *)mediaRemoteSymbol(name);
}

static NSString *optionalMediaRemoteString(const char *name) {
    CFStringRef *pointer = optionalMediaRemoteSymbol(name);
    return pointer ? (__bridge NSString *)*pointer : nil;
}

/// The value of a Now Playing info key, when it has the expected type. A key this macOS does not export reads as
/// absent, the same as a key the app did not publish.
static id typedValue(NSDictionary *info, const char *key, Class type) {
    NSString *name = optionalMediaRemoteString(key);
    id value = name ? info[name] : nil;
    return [value isKindOfClass:type] ? value : nil;
}

static NSNumber *finiteValue(id value) {
    return [value isKindOfClass:[NSNumber class]] && isfinite([value doubleValue]) ? value : nil;
}

static NSNumber *finiteNumber(NSDictionary *info, const char *key) {
    return finiteValue(typedValue(info, key, [NSNumber class]));
}

/// A property of a private MediaRemote object, read by name, or nil when this macOS does not have it. KVC throws
/// for a key the class lacks, and the property names come from inspecting the running system.
static id propertyValue(id object, NSString *key) {
    @try {
        return [object valueForKey:key];
    } @catch (NSException *exception) {
        return nil;
    }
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

#pragma mark Playback queue

static MRGetSupportedCommandsFunction getSupportedCommands;
static MRCommandInfoGetCommandFunction commandOfInfo;
static MRCommandInfoGetEnabledFunction isInfoEnabled;
static MRCommandInfoCopyOptionsFunction copyInfoOptions;
static MRCreateQueueRequestFunction createQueueRequest;
static MRQueueRequestSetFlagFunction setRequestIncludesInfo;
static MRQueueRequestSetFlagFunction setRequestIncludesMetadata;
static MRQueueRequestSetFlagFunction setRequestIncludesArtwork;
static MRRequestQueueFunction requestPlaybackQueue;
static MRQueueCopyItemsFunction copyQueueItems;
static MRItemGetIdentifierFunction itemIdentifier;
static MRItemCopyInfoFunction copyItemInfo;
static MRItemGetArtworkFunction itemArtwork;

/// Loads the playback queue functions once. The queue fields need all of them, and without them a line simply
/// has no queue fields: Now Playing works on systems that lack one.
static BOOL canReadQueue(void) {
    static BOOL available;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        getSupportedCommands = (MRGetSupportedCommandsFunction)optionalMediaRemoteSymbol("MRMediaRemoteGetSupportedCommands");
        commandOfInfo = (MRCommandInfoGetCommandFunction)optionalMediaRemoteSymbol("MRMediaRemoteCommandInfoGetCommand");
        isInfoEnabled = (MRCommandInfoGetEnabledFunction)optionalMediaRemoteSymbol("MRMediaRemoteCommandInfoGetEnabled");
        copyInfoOptions = (MRCommandInfoCopyOptionsFunction)optionalMediaRemoteSymbol("MRMediaRemoteCommandInfoCopyOptions");
        createQueueRequest = (MRCreateQueueRequestFunction)optionalMediaRemoteSymbol("MRPlaybackQueueRequestCreateDefaultWithRange");
        setRequestIncludesInfo = (MRQueueRequestSetFlagFunction)optionalMediaRemoteSymbol("MRPlaybackQueueRequestSetIncludeInfo");
        setRequestIncludesMetadata = (MRQueueRequestSetFlagFunction)optionalMediaRemoteSymbol("MRPlaybackQueueRequestSetIncludeMetadata");
        setRequestIncludesArtwork = (MRQueueRequestSetFlagFunction)optionalMediaRemoteSymbol("MRPlaybackQueueRequestSetIncludeArtwork");
        requestPlaybackQueue = (MRRequestQueueFunction)optionalMediaRemoteSymbol("MRMediaRemoteRequestNowPlayingPlaybackQueue");
        copyQueueItems = (MRQueueCopyItemsFunction)optionalMediaRemoteSymbol("MRPlaybackQueueCopyContentItems");
        itemIdentifier = (MRItemGetIdentifierFunction)optionalMediaRemoteSymbol("MRContentItemGetIdentifier");
        copyItemInfo = (MRItemCopyInfoFunction)optionalMediaRemoteSymbol("MRContentItemCopyNowPlayingInfo");
        itemArtwork = (MRItemGetArtworkFunction)optionalMediaRemoteSymbol("MRContentItemGetArtworkData");
        available = getSupportedCommands && commandOfInfo && isInfoEnabled && createQueueRequest && setRequestIncludesInfo
            && setRequestIncludesMetadata && setRequestIncludesArtwork && requestPlaybackQueue && copyQueueItems
            && itemIdentifier && copyItemInfo && itemArtwork;
    });
    return available;
}

/// Reads which queue commands the app accepts: PlayItemInPlaybackQueue (131), RemoveFromPlaybackQueue (129) and
/// ReorderPlaybackQueue (130), by the names a line gives them.
static void readQueueAbilities(void (^completion)(NSArray<NSString *> *abilities)) {
    if (!canReadQueue()) {
        completion(@[]);
        return;
    }
    getSupportedCommands(dispatch_get_main_queue(), ^(CFArrayRef commandInfos) {
        NSMutableSet<NSNumber *> *enabled = [NSMutableSet set];
        for (id commandInfo in (__bridge NSArray *)commandInfos) {
            if (isInfoEnabled(commandInfo)) [enabled addObject:@(commandOfInfo(commandInfo))];
        }
        NSMutableArray<NSString *> *abilities = [NSMutableArray array];
        if ([enabled containsObject:@131]) [abilities addObject:@"play"];
        if ([enabled containsObject:@129]) [abilities addObject:@"remove"];
        if ([enabled containsObject:@130]) [abilities addObject:@"reorder"];
        completion(abilities);
    });
}

static NSNumber *isShuffling(NSDictionary *options) {
    switch (finiteNumber(options, "kMRMediaRemoteCommandInfoShuffleMode").integerValue) {
        case shuffleOff: return @NO;
        case shuffleAlbums:
        case shuffleSongs: return @YES;
        default: return nil;
    }
}

static NSString *repeatModeName(NSDictionary *options) {
    switch (finiteNumber(options, "kMRMediaRemoteCommandInfoRepeatMode").integerValue) {
        case repeatOff: return @"off";
        case repeatOne: return @"one";
        case repeatAll: return @"all";
        default: return nil;
    }
}

static void readPublishedModes(void (^completion)(NSNumber *shuffle, NSString *repeatMode)) {
    if (!canReadQueue() || !copyInfoOptions) {
        completion(nil, nil);
        return;
    }
    getSupportedCommands(dispatch_get_main_queue(), ^(CFArrayRef commandInfos) {
        NSNumber *shuffle = nil;
        NSString *repeatMode = nil;
        for (id commandInfo in (__bridge NSArray *)commandInfos) {
            if (!isInfoEnabled(commandInfo)) continue;
            uint32_t command = commandOfInfo(commandInfo);
            if (command != changeShuffleModeCommand && command != changeRepeatModeCommand) continue;
            NSDictionary *options = (__bridge_transfer NSDictionary *)copyInfoOptions(commandInfo);
            if (command == changeShuffleModeCommand) shuffle = isShuffling(options);
            if (command == changeRepeatModeCommand) repeatMode = repeatModeName(options);
        }
        completion(shuffle, repeatMode);
    });
}

/// Reads the app's playback queue from the current song on, with each song's info, metadata and small artwork.
/// Hands back nil when the app has no queue, or when it has not answered within two seconds: the queue comes from
/// the app itself, and a hung app must not hold up the rest of the line.
static void readPlaybackQueue(void (^completion)(NSArray *items)) {
    if (!canReadQueue()) {
        completion(nil);
        return;
    }
    id request = (__bridge_transfer id)createQueueRequest(0, upNextLimit + 1);
    setRequestIncludesInfo(request, YES);
    setRequestIncludesMetadata(request, YES);
    setRequestIncludesArtwork(request, YES);
    @try {
        // MediaRemote exports no function for the artwork size. Without these the app sends its default size,
        // which only makes the line longer.
        [request setValue:@96 forKey:@"artworkWidth"];
        [request setValue:@96 forKey:@"artworkHeight"];
    } @catch (NSException *exception) {
    }

    __block BOOL finished = NO;
    void (^finish)(NSArray *) = ^(NSArray *items) {
        if (finished) return;
        finished = YES;
        completion(items);
    };
    requestPlaybackQueue(request, nil, nil, dispatch_get_main_queue(), ^(id queue, id error) {
        finish(queue ? (__bridge_transfer NSArray *)copyQueueItems(queue) : nil);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        finish(nil);
    });
}

/// A FourCC such as 1902207331 as its four characters, "qaac", or nil when they are not printable.
static NSString *fourCharacterCode(uint32_t code) {
    unsigned char characters[4] = {(unsigned char)(code >> 24), (unsigned char)(code >> 16),
                                   (unsigned char)(code >> 8), (unsigned char)code};
    for (int index = 0; index < 4; index++) {
        if (characters[index] < 0x20 || characters[index] > 0x7e) return nil;
    }
    return [[NSString alloc] initWithBytes:characters length:4 encoding:NSASCIIStringEncoding];
}

/// The `audioFormat` field, from the current song's MRContentItemMetadataAudioFormat.
static NSDictionary *audioFormat(id format) {
    if (!format) return nil;
    NSNumber *codec = finiteValue(propertyValue(format, @"codec"));
    NSMutableDictionary *value = [NSMutableDictionary dictionary];
    value[@"codec"] = codec ? fourCharacterCode(codec.unsignedIntValue) : nil;
    value[@"sampleRate"] = finiteValue(propertyValue(format, @"sampleRate"));
    value[@"bitDepth"] = @([finiteValue(propertyValue(format, @"bitDepth")) integerValue]);
    value[@"spatialized"] = @([finiteValue(propertyValue(format, @"spatialized")) boolValue]);
    value[@"multiChannel"] = @([finiteValue(propertyValue(format, @"multiChannel")) boolValue]);
    value[@"tier"] = @([finiteValue(propertyValue(format, @"tier")) integerValue]);
    return value;
}

/// The `transition` field, from the current song's transitionInfo dictionary.
static NSDictionary *transition(id transitionInfo) {
    if (![transitionInfo isKindOfClass:[NSDictionary class]]) return nil;
    NSNumber *start = finiteValue(transitionInfo[@"startTime"]);
    NSNumber *end = finiteValue(transitionInfo[@"endTime"]);
    NSNumber *style = finiteValue(transitionInfo[@"style"]);
    if (!start || !end || !style) return nil;
    return @{@"start": start, @"end": end, @"style": @(style.integerValue)};
}

/// One song after the current one, as `queue` lists it, or nil without the identifier that queue commands name.
static NSDictionary *queueEntry(id item) {
    NSString *identifier = (__bridge NSString *)itemIdentifier(item);
    if (identifier.length == 0) return nil;
    NSDictionary *info = (__bridge_transfer NSDictionary *)copyItemInfo(item);
    NSMutableDictionary *entry = [NSMutableDictionary dictionary];
    entry[@"id"] = identifier;
    entry[@"title"] = typedValue(info, "kMRMediaRemoteNowPlayingInfoTitle", [NSString class]);
    entry[@"artist"] = typedValue(info, "kMRMediaRemoteNowPlayingInfoArtist", [NSString class]);
    entry[@"album"] = typedValue(info, "kMRMediaRemoteNowPlayingInfoAlbum", [NSString class]);
    entry[@"duration"] = finiteNumber(info, "kMRMediaRemoteNowPlayingInfoDuration");
    NSData *artwork = (__bridge NSData *)itemArtwork(item);
    if (artwork.length > 0) entry[@"artworkData"] = [artwork base64EncodedStringWithOptions:0];
    return entry;
}

/// Adds what the playback queue tells about the current song and the songs after it. `items` starts at the
/// current song, which `currentID` names; when no item matches, the first one is current.
static void addQueueFields(NSMutableDictionary *line, NSString *currentID, NSArray<NSString *> *abilities,
                           NSArray *items) {
    NSUInteger current = [items indexOfObjectPassingTest:^BOOL(id item, NSUInteger index, BOOL *stop) {
        return [currentID isEqualToString:(__bridge NSString *)itemIdentifier(item)];
    }];
    if (current == NSNotFound) current = 0;
    if (current < items.count) {
        id metadata = propertyValue(items[current], @"metadata");
        line[@"audioFormat"] = audioFormat(propertyValue(metadata, @"activeFormat"));
        line[@"transition"] = transition(propertyValue(metadata, @"transitionInfo"));
    }
    if (abilities.count == 0) return;
    line[@"queueAbilities"] = abilities;
    if (!items) return;
    NSMutableArray *upcoming = [NSMutableArray array];
    for (NSUInteger index = current + 1; index < items.count && (long)upcoming.count < upNextLimit; index++) {
        NSDictionary *entry = queueEntry(items[index]);
        if (entry) [upcoming addObject:entry];
    }
    line[@"queue"] = upcoming;
}

static NSString *jsonLine(NSDictionary *info, BOOL playing, int pid, NSString *bundleIdentifier,
                          NSArray<NSString *> *queueAbilities, NSArray *queueItems,
                          NSNumber *shuffle, NSString *repeatMode) {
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

        NSString *itemID = typedValue(info, "kMRMediaRemoteNowPlayingInfoContentItemIdentifier", [NSString class]);
        NSNumber *inTransition = typedValue(info, "kMRMediaRemoteNowPlayingInfoIsInTransition", [NSNumber class]);
        line[@"contentItemID"] = itemID;
        if (inTransition) line[@"inTransition"] = @(inTransition.boolValue);
        addQueueFields(line, itemID, queueAbilities, queueItems);
        line[@"shuffle"] = shuffle;
        line[@"repeatMode"] = repeatMode;
    }

    NSData *json = [NSJSONSerialization dataWithJSONObject:line
                                                   options:NSJSONWritingSortedKeys | NSJSONWritingWithoutEscapingSlashes
                                                     error:nil];
    return [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
}

#pragma mark Fetching

/// Reads everything a line needs and hands back the line on the main queue.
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
    __block NSArray<NSString *> *queueAbilities = nil;
    __block NSArray *queueItems = nil;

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
    dispatch_group_enter(group);
    readQueueAbilities(^(NSArray<NSString *> *abilities) {
        queueAbilities = abilities;
        if (abilities.count == 0) {
            dispatch_group_leave(group);
            return;
        }
        readPlaybackQueue(^(NSArray *items) {
            queueItems = items;
            dispatch_group_leave(group);
        });
    });

    dispatch_group_notify(group, main, ^{
        readPublishedModes(^(NSNumber *shuffle, NSString *repeatMode) {
            NSString *title = typedValue(info, "kMRMediaRemoteNowPlayingInfoTitle", [NSString class]);
            completion(jsonLine(info, playing, pid, bundleIdentifier, queueAbilities, queueItems, shuffle, repeatMode),
                       title.length > 0);
        });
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

/// Runs `handler` on the main queue for every notification named `name`. A nil name, one this macOS does not
/// export, is skipped.
static void observe(NSString *name, void (^handler)(void)) {
    if (!name) return;
    [NSNotificationCenter.defaultCenter addObserverForName:name
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) { handler(); }];
}

#pragma mark Entry point

/// Called by perl as an XSUB, so it receives the interpreter and the CV, which it ignores. Never returns.
__attribute__((visibility("default")))
void mentra_bridge_stream(void *interpreter, void *cv) {
    exitWithParent();
    ((MRRegisterFunction)mediaRemoteSymbol("MRMediaRemoteRegisterForNowPlayingNotifications"))(dispatch_get_main_queue());
    MRSetWantsNotificationsFunction setWantsCommandChanges = (MRSetWantsNotificationsFunction)
        optionalMediaRemoteSymbol("MRMediaRemoteSetWantsSupportedCommandsChangedNotifications");
    if (setWantsCommandChanges) setWantsCommandChanges(true);

    observe(mediaRemoteString("kMRMediaRemoteNowPlayingInfoDidChangeNotification"), ^{ refresh(); });
    observe(mediaRemoteString("kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"), ^{ refresh(); });
    observe(optionalMediaRemoteString("kMRMediaRemoteNowPlayingPlaybackQueueDidChangeNotification"), ^{ refresh(); });
    observe(optionalMediaRemoteString("kMRPlaybackQueueContentItemsChangedNotification"), ^{ refresh(); });
    observe(optionalMediaRemoteString("kMRMediaRemoteSupportedCommandsDidChangeNotification"), ^{ refresh(); });
    observe(mediaRemoteString("kMRMediaRemoteNowPlayingApplicationDidChangeNotification"), ^{
        titleRetriesLeft = 6;
        refresh();
    });

    titleRetriesLeft = 6;
    refresh();
    CFRunLoopRun();
    exit(0);
}
