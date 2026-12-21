// Prints every media session of the Mac (the apps with a Now Playing session, not only the active one) as a JSON
// array on stdout. MediaRemote only answers platform binaries since macOS 15.4, so `media-sessions.pl` loads this
// library into /usr/bin/perl and calls `media_sessions_list`.
#import <Foundation/Foundation.h>
#include <dlfcn.h>

typedef void (*GetClientsFn)(dispatch_queue_t, void (^)(CFArrayRef));
typedef id (*GetLocalOriginFn)(void);
typedef id (*PlayerPathCreateFn)(id, id, id);
typedef void (*GetInfoForPlayerFn)(id, int, dispatch_queue_t, void (^)(CFDictionaryRef));

static const int64_t timeoutNanoseconds = 2 * NSEC_PER_SEC;

static NSArray *clients(GetClientsFn getClients, dispatch_queue_t queue) {
  __block NSArray *list = @[];
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  getClients(queue, ^(CFArrayRef items) {
    if (items) {
      list = [(__bridge NSArray *)items copy];
    }
    dispatch_semaphore_signal(done);
  });
  dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, timeoutNanoseconds));
  return list;
}

static NSDictionary *info(GetInfoForPlayerFn getInfo, id path, dispatch_queue_t queue) {
  __block NSDictionary *result = @{};
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  getInfo(path, 1, queue, ^(CFDictionaryRef dictionary) {
    if (dictionary) {
      result = [(__bridge NSDictionary *)dictionary copy];
    }
    dispatch_semaphore_signal(done);
  });
  dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, timeoutNanoseconds));
  return result;
}

static id value(id object, NSString *key) {
  @try {
    return [object valueForKey:key];
  } @catch (NSException *exception) {
    return nil;
  }
}

static void fail(NSString *message) {
  fprintf(stderr, "%s\n", message.UTF8String);
  exit(1);
}

void media_sessions_list(void) {
  @autoreleasepool {
    void *mediaRemote =
        dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    GetClientsFn getClients = (GetClientsFn)dlsym(mediaRemote, "MRMediaRemoteGetNowPlayingClients");
    GetLocalOriginFn getLocalOrigin = (GetLocalOriginFn)dlsym(mediaRemote, "MRMediaRemoteGetLocalOrigin");
    PlayerPathCreateFn createPath = (PlayerPathCreateFn)dlsym(mediaRemote, "MRNowPlayingPlayerPathCreate");
    GetInfoForPlayerFn getInfo = (GetInfoForPlayerFn)dlsym(mediaRemote, "MRMediaRemoteGetNowPlayingInfoForPlayer");
    if (!getClients || !getLocalOrigin || !createPath || !getInfo) {
      fail(@"MediaRemote lacks the functions to list the media sessions");
    }
    dispatch_queue_t queue = dispatch_queue_create("nailgun.media-sessions", NULL);
    id origin = getLocalOrigin();
    NSMutableArray *sessions = [NSMutableArray array];
    for (id client in clients(getClients, queue)) {
      NSMutableDictionary *session = [NSMutableDictionary dictionary];
      session[@"bundleIdentifier"] = value(client, @"bundleIdentifier");
      session[@"processIdentifier"] = value(client, @"processIdentifier");
      session[@"displayName"] = value(client, @"displayName");
      NSDictionary *details = info(getInfo, createPath(origin, client, nil), queue);
      NSDictionary *keys = @{
        @"title" : @"kMRMediaRemoteNowPlayingInfoTitle",
        @"artist" : @"kMRMediaRemoteNowPlayingInfoArtist",
        @"album" : @"kMRMediaRemoteNowPlayingInfoAlbum",
        @"playbackRate" : @"kMRMediaRemoteNowPlayingInfoPlaybackRate",
        @"elapsedTime" : @"kMRMediaRemoteNowPlayingInfoElapsedTime",
        @"duration" : @"kMRMediaRemoteNowPlayingInfoDuration",
      };
      for (NSString *key in keys) {
        id field = details[keys[key]];
        if ([field isKindOfClass:[NSString class]] || [field isKindOfClass:[NSNumber class]]) {
          session[key] = field;
        }
      }
      [sessions addObject:session];
    }
    NSError *error = nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:sessions options:NSJSONWritingSortedKeys error:&error];
    if (!json) {
      fail([NSString stringWithFormat:@"Could not write the media sessions as JSON: %@", error]);
    }
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
  }
}
