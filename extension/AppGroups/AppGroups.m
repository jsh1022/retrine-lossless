// Spotify's App Groups and its extension-credentials keychain group, redirected into groups the
// sideload signature really has.
//
// The main app hands the home screen widget everything it shows through UserDefaults suites named
// group.com.spotify.client.widget, .widget.data and .widget.lifecycle. Those groups belong to
// Spotify's team, so a re-signed IPA never has them: its profile carries groups of its own
// (group.<hash>.N from a paid certificate service, something else from AltStore), each process
// then gets a private, empty suite, and the widget stays on its "Open Spotify and play" placeholder.
//
// This dylib is loaded by Spotify and its Widget, Intents and NotificationService extensions
// (scripts/pipeline.sh adds the load command to each extension). In each it maps every group.*
// identifier the process is not entitled to onto a folder inside one group it is entitled to, the
// same folder in every process, so the suites and container files meet again. It is plain runtime
// swizzling, no Substrate, because the extensions carry nothing else of the tweak.
//
// Keychain: the app saves the login the Siri and notification extensions sign in with under
// the access group 8W66MEA7DD.com.spotify.client.extension-credentials, built from Spotify's team id
// in SpotifyShared. A re-signed process is not entitled to it (errSecMissingEntitlement), so Siri asks
// to verify the account (issue #60). Every SPTKeychainManager call builds its query in
// getBaseDictionaryForDomain:key:accessGroup:accessAttr:synchronizable:, and there that group is
// swapped for one the signature has, the same in the app and every extension.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <os/log.h>
#import <sys/stat.h>

typedef struct __SecTask *SecTaskRef;
extern SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task, CFStringRef entitlement, CFErrorRef *error);

@interface NSUserDefaults (SGAppGroups)
- (instancetype)_initWithSuiteName:(NSString *)suiteName container:(NSURL *)container;
@end

static os_log_t sLog;
static NSArray<NSString *> *sEntitled;
static os_unfair_lock sContainerCacheLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, NSURL *> *sContainerCache;
static NSURL *(*sOrigContainerURL)(id, SEL, NSString *);
static id (*sOrigInitWithSuiteName)(id __attribute__((ns_consumed)), SEL, NSString *) NS_RETURNS_RETAINED;

static NSString *const kCredentialsGroupSuffix = @".com.spotify.client.extension-credentials";
static NSArray<NSString *> *sKeychainEntitled;
static NSString *sKeychainGroup;
static id (*sOrigBaseDictionary)(id, SEL, id, id, NSString *, id, BOOL);

static NSArray<NSString *> *EntitledGroups(CFStringRef entitlement) {
  SecTaskRef task = SecTaskCreateFromSelf(NULL);
  if (!task) return @[];
  CFTypeRef value = SecTaskCopyValueForEntitlement(task, entitlement, NULL);
  CFRelease(task);
  NSArray *groups = CFBridgingRelease(value);
  if (![groups isKindOfClass:NSArray.class]) return @[];
  // Sorted, so the app and its extensions pick the same host group whatever order the signer wrote.
  return [groups sortedArrayUsingSelector:@selector(compare:)];
}

static BOOL EnsurePreferencesDirectory(NSURL *container) {
  NSURL *prefs = [container URLByAppendingPathComponent:@"Library/Preferences" isDirectory:YES];
  struct stat st;
  if (stat(prefs.fileSystemRepresentation, &st) == 0) return S_ISDIR(st.st_mode);
  return [NSFileManager.defaultManager createDirectoryAtURL:prefs
      withIntermediateDirectories:YES attributes:nil error:NULL];
}

typedef NS_ENUM(NSInteger, SGRedirectResult) {
  SGRedirectNone,
  SGRedirectReady,
  SGRedirectFailed,
};

// The folder that stands in for `group`, distinguishing a failed preparation from a group that
// needs no redirection (directly entitled, non-group, or no entitled host container).
static SGRedirectResult RedirectedContainer(NSString *group, NSURL **outURL) {
  if (outURL) *outURL = nil;
  if (![group isKindOfClass:NSString.class] || ![group hasPrefix:@"group."]) return SGRedirectNone;
  if ([sEntitled containsObject:group]) return SGRedirectNone;
  os_unfair_lock_lock(&sContainerCacheLock);
  NSURL *cached = sContainerCache[group];
  os_unfair_lock_unlock(&sContainerCacheLock);
  if (cached) {
    if (outURL) *outURL = cached;
    return SGRedirectReady;
  }
  NSFileManager *fm = NSFileManager.defaultManager;
  // AltStore and SideStore register the original group with the team appended, which is the
  // real thing already.
  NSString *prefix = [group stringByAppendingString:@"."];
  for (NSString *entitled in sEntitled) {
    if ([entitled hasPrefix:prefix]) {
      NSURL *url = sOrigContainerURL(fm, @selector(containerURLForSecurityApplicationGroupIdentifier:), entitled);
      if (url) {
        os_unfair_lock_lock(&sContainerCacheLock);
        sContainerCache[group] = url;
        os_unfair_lock_unlock(&sContainerCacheLock);
        if (outURL) *outURL = url;
        return SGRedirectReady;
      }
      return SGRedirectNone;
    }
  }
  for (NSString *entitled in sEntitled) {
    NSURL *host = sOrigContainerURL(fm, @selector(containerURLForSecurityApplicationGroupIdentifier:), entitled);
    if (!host) continue;
    NSURL *url = [host URLByAppendingPathComponent:group isDirectory:YES];
    if (EnsurePreferencesDirectory(url)) {
      os_unfair_lock_lock(&sContainerCacheLock);
      sContainerCache[group] = url;
      os_unfair_lock_unlock(&sContainerCacheLock);
      if (outURL) *outURL = url;
      return SGRedirectReady;
    }
    if (sLog) os_log(sLog, "[spotifyglass] appgroups: failed to prepare preferences container");
    return SGRedirectFailed;
  }
  return SGRedirectNone;
}

static NSURL *SGContainerURL(id self, SEL _cmd, NSString *group) {
  NSURL *url = nil;
  switch (RedirectedContainer(group, &url)) {
    case SGRedirectReady: return url;
    case SGRedirectFailed: return nil;
    case SGRedirectNone: return sOrigContainerURL(self, _cmd, group);
  }
}

// initWithSuiteName: is the public door every UserDefaults(suiteName:) goes through; the container
// variant is what App Group suites resolve to inside Foundation, so it is handed the stand-in.
static id SGInitWithSuiteName(NSUserDefaults *self __attribute__((ns_consumed)), SEL _cmd, NSString *suite) NS_RETURNS_RETAINED {
  NSURL *url = nil;
  switch (RedirectedContainer(suite, &url)) {
    case SGRedirectReady:
      if ([self respondsToSelector:@selector(_initWithSuiteName:container:)]) {
        if (sLog) os_log(sLog, "[spotifyglass] appgroups: redirected settings container");
        return [self _initWithSuiteName:suite container:url];
      }
      return sOrigInitWithSuiteName(self, _cmd, suite);
    case SGRedirectFailed:
      return nil;
    case SGRedirectNone:
      return sOrigInitWithSuiteName(self, _cmd, suite);
  }
}

// The group the extension credentials go in: the signer's own copy of Spotify's (AltStore re-teams
// it), else the first entitled one in sorted order. A TEAM.* entry is used as it is, not expanded, so it is
// allowed whether or not securityd matches the wildcard. com.apple.token is CryptoTokenKit's.
static NSString *CredentialsGroup(void) {
  for (NSString *group in sKeychainEntitled) {
    if ([group hasSuffix:kCredentialsGroupSuffix]) return group;
  }
  for (NSString *group in sKeychainEntitled) {
    if (![group isEqualToString:@"com.apple.token"]) return group;
  }
  return nil;
}

static id SGBaseDictionary(id self, SEL _cmd, id domain, id key, NSString *group, id attr, BOOL sync) {
  // Only Spotify's extension credentials group, and only when the signature lacks it: TrollStore keeps
  // Spotify's entitlements and is left alone, and the Watch groups never match the suffix.
  if ([group isKindOfClass:NSString.class] && [group hasSuffix:kCredentialsGroupSuffix] && ![sKeychainEntitled containsObject:group]) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ os_log(sLog, "[spotifyglass] keychain: redirected credentials group"); });
    group = sKeychainGroup;
  }
  return sOrigBaseDictionary(self, _cmd, domain, key, group, attr, sync);
}

// SpotifyShared is a direct dependency of the app and of every extension, so its classes are
// registered before this constructor runs.
static void InstallKeychainHook(void) {
  sKeychainEntitled = EntitledGroups(CFSTR("keychain-access-groups"));
  sKeychainGroup = CredentialsGroup();
  if (!sKeychainGroup) return;
  Method m = class_getInstanceMethod(objc_getClass("SPTKeychainManagerImpl"),
                                     @selector(getBaseDictionaryForDomain:key:accessGroup:accessAttr:synchronizable:));
  if (!m) {
    os_log(sLog, "[spotifyglass] keychain: no -[SPTKeychainManagerImpl getBaseDictionaryForDomain:...]");
    return;
  }
  sOrigBaseDictionary = (void *)method_setImplementation(m, (IMP)SGBaseDictionary);
}

static void InstallAppGroups(void) {
  sLog = os_log_create("spotifyglass", "appgroups");
  InstallKeychainHook();
  sEntitled = EntitledGroups(CFSTR("com.apple.security.application-groups"));
  if (sEntitled.count == 0) return;
  sContainerCache = [NSMutableDictionary dictionary];

  Method m = class_getInstanceMethod(NSFileManager.class, @selector(containerURLForSecurityApplicationGroupIdentifier:));
  sOrigContainerURL = (void *)method_setImplementation(m, (IMP)SGContainerURL);
  m = class_getInstanceMethod(NSUserDefaults.class, @selector(initWithSuiteName:));
  sOrigInitWithSuiteName = (void *)method_setImplementation(m, (IMP)SGInitWithSuiteName);
}

__attribute__((constructor)) static void SGAppGroupsInit(void) {
  @autoreleasepool { InstallAppGroups(); }
}
