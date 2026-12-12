#import "SGLosslessStore.h"
#import <AudioToolbox/AudioToolbox.h>

static NSString *const kIndex = @".index.plist";   // track URI -> file name

NSString *SGLosslessStoreDirectory(void) {
    static NSString *directory;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        directory = [documents stringByAppendingPathComponent:@"Lossless"];
    });
    // Made again on every call: a folder the user deletes in Files comes back, and its date is read each second.
    [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
    return directory;
}

static NSString *indexPath(void) {
    return [SGLosslessStoreDirectory() stringByAppendingPathComponent:kIndex];
}

static NSString *folded(NSString *text) {
    return [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]
        stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
}

// A file's title tag and length, read once per file and kept by name and modification date. Lossless.x
// looks things up on one serial queue, which is all that touches the cache.
static NSDictionary *tags(NSString *path) {
    static NSMutableDictionary<NSString *, NSDictionary *> *cache;
    if (!cache) cache = [NSMutableDictionary dictionary];
    NSDate *modified = [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL].fileModificationDate;
    NSString *key = [NSString stringWithFormat:@"%@|%f", path, modified.timeIntervalSince1970];
    if (cache[key]) return cache[key];
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    AudioFileID file;
    if (AudioFileOpenURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], kAudioFileReadPermission, 0, &file) == noErr) {
        CFDictionaryRef info = NULL;
        UInt32 size = sizeof info;
        if (AudioFileGetProperty(file, kAudioFilePropertyInfoDictionary, &size, &info) == noErr && info) {
            NSDictionary *read = CFBridgingRelease(info);
            if (read[@kAFInfoDictionary_Title]) found[@"title"] = read[@kAFInfoDictionary_Title];
            if (read[@kAFInfoDictionary_ApproximateDurationInSeconds]) found[@"duration"] = @([read[@kAFInfoDictionary_ApproximateDurationInSeconds] doubleValue]);
        }
        AudioFileClose(file);
    }
    cache[key] = found;
    return found;
}

static NSDictionary *cachedIndex(void) {
    NSString *path = indexPath();
    int err = 0;
    NSArray<NSNumber *> *generation = statGeneration(path, &err);
    if (!generation) {
        sg_indexCache = nil;
        sg_indexGeneration = nil;
        return err == ENOENT ? nil : [NSDictionary dictionaryWithContentsOfFile:path];
    }
    uint64_t revision = atomic_load(&sg_revision);
    if (sg_indexCache && sg_indexRevision == revision && [sg_indexGeneration isEqual:generation]) {
        return sg_indexCache;
    }
    NSDictionary *loaded = [NSDictionary dictionaryWithContentsOfFile:path];
    NSArray<NSNumber *> *after = statGeneration(path, NULL);
    if (loaded && after && [after isEqual:generation] && atomic_load(&sg_revision) == revision) {
        sg_indexCache = loaded;
        sg_indexGeneration = after;
        sg_indexRevision = revision;
    } else {
        sg_indexCache = nil;
        sg_indexGeneration = nil;
    }
    return loaded;
}

static NSArray<NSString *> *audioFilesIn(NSString *directory) {
    NSArray<NSString *> *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:NULL];
    if (!names) return nil;
    NSMutableArray<NSString *> *audio = [NSMutableArray arrayWithCapacity:names.count];
    for (NSString *name in names) {
        NSString *extension = name.pathExtension.lowercaseString;
        if ([@[@"flac", @"m4a", @"caf"] containsObject:extension]) [audio addObject:name];
    }
    return audio;
}

static NSArray<NSString *> *cachedAudioFiles(NSString *directory) {
    int err = 0;
    NSArray<NSNumber *> *generation = statGeneration(directory, &err);
    if (!generation) {
        sg_dirFiles = nil;
        sg_dirGeneration = nil;
        return err == ENOENT ? nil : audioFilesIn(directory);
    }
    uint64_t revision = atomic_load(&sg_revision);
    if (sg_dirFiles && sg_dirRevision == revision && [sg_dirGeneration isEqual:generation]) {
        return sg_dirFiles;
    }
    NSArray<NSString *> *audio = audioFilesIn(directory);
    NSArray<NSNumber *> *after = statGeneration(directory, NULL);
    if (audio && after && [after isEqual:generation] && atomic_load(&sg_revision) == revision) {
        sg_dirFiles = audio;
        sg_dirGeneration = after;
        sg_dirRevision = revision;
    } else {
        sg_dirFiles = nil;
        sg_dirGeneration = nil;
    }
    return audio;
}

static NSString *find(NSString *uri, NSString *title, double duration) {
    NSString *directory = SGLosslessStoreDirectory();
    NSDictionary *index = [NSDictionary dictionaryWithContentsOfFile:indexPath()];
    NSString *known = index[uri];
    if (known) {
        NSString *path = [directory stringByAppendingPathComponent:known];
        if ([NSFileManager.defaultManager fileExistsAtPath:path]) return path;
    }
    if (!title.length) return nil;
    NSString *wanted = folded(title);
    for (NSString *name in cachedAudioFiles(directory)) {
        NSString *path = [directory stringByAppendingPathComponent:name];
        NSDictionary *tag = tags(path);
        NSString *fileTitle = tag[@"title"];
        BOOL titled = fileTitle ? [folded(fileTitle) isEqualToString:wanted]
                                : [folded(name.stringByDeletingPathExtension) containsString:wanted];
        if (titled && (duration < 0 || fabs([tag[@"duration"] doubleValue] - duration) <= 2)) return path;
    }
    return nil;
}

NSString *SGLosslessStoreFile(NSString *uri, NSString *title, double duration) {
    return duration > 0 ? find(uri, title, duration) : find(uri, @"", 0);
}

BOOL SGLosslessStoreHas(NSString *uri, NSString *title) {
    return find(uri, title, -1) != nil;
}

void SGLosslessStoreRemember(NSString *uri, NSString *path) {
    NSMutableDictionary *index = [NSMutableDictionary dictionaryWithContentsOfFile:indexPath()] ?: [NSMutableDictionary dictionary];
    if ([index[uri] isEqualToString:path.lastPathComponent]) return;
    index[uri] = path.lastPathComponent;
    [index writeToFile:indexPath() atomically:YES];
}
