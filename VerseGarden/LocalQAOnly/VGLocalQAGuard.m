// Shared DEBUG-only QA guard. Machine-specific values come from private build metadata.
#import <Foundation/Foundation.h>
#import <TargetConditionals.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include <unistd.h>
#include <stdlib.h>
#include <string.h>
#if DEBUG
static BOOL VGQAEnvEquals(const char *key, const char *expected) {
    const char *value = getenv(key); return value && strcmp(value, expected) == 0;
}
static void VGQABlock(NSString *reason) {
    fprintf(stderr, "VerseGarden QA BLOCKED: %s\n", reason.UTF8String); fflush(stderr); exit(78);
}
__attribute__((constructor)) static void VGLocalQAStartupGuard(void) {
#if !VG_LOCAL_QA
    if (!VGQAEnvEquals("VG_PERSISTENT_QA", "1") && !VGQAEnvEquals("VG_ACCOUNT_DELETION_EMULATOR", "1")) return;
#endif
    @autoreleasepool {
#if !TARGET_OS_SIMULATOR && !defined(VG_QA_GUARD_TEST)
        VGQABlock(@"This QA build requires the dedicated Simulator.");
#endif
#if VG_LOCAL_QA
#ifdef VG_QA_GUARD_TEST
        const char *testPath = getenv("VG_QA_TEST_INFO_PATH");
        NSDictionary *info = testPath ? [NSDictionary dictionaryWithContentsOfFile:[NSString stringWithUTF8String:testPath]] : nil;
#else
        NSDictionary *info = NSBundle.mainBundle.infoDictionary;
#endif
        NSDictionary *configuration = info[@"VGLocalQA"];
        NSString *simulator = configuration[@"simulatorID"];
        NSString *environmentID = configuration[@"environmentID"];
        if (![configuration isKindOfClass:NSDictionary.class]
            || ![configuration[@"projectID"] isEqual:@"demo-versegarden-deletion-phase1"]
            || ![configuration[@"host"] isEqual:@"127.0.0.1"]
            || ![configuration[@"authPort"] isEqual:@39099]
            || ![configuration[@"firestorePort"] isEqual:@38080]
            || ![configuration[@"functionsPort"] isEqual:@35001]
            || ![simulator isKindOfClass:NSString.class] || !simulator.length
            || ![environmentID isKindOfClass:NSString.class] || !environmentID.length) VGQABlock(@"LocalQA build metadata is missing or invalid.");
        const char *expected = simulator.UTF8String;
        const char *environment = environmentID.UTF8String;
#else
        if (!VGQAEnvEquals("VG_PERSISTENT_QA", "1")) VGQABlock(@"Persistent QA marker is missing.");
        if (!VGQAEnvEquals("VG_ACCOUNT_DELETION_EMULATOR", "1")) VGQABlock(@"Emulator flag is missing.");
        const char *expected = getenv("VG_PERSISTENT_QA_SIMULATOR");
        const char *environment = getenv("VG_PERSISTENT_QA_ENVIRONMENT");
#endif
        if (!expected || !*expected || !VGQAEnvEquals("SIMULATOR_UDID", expected)) VGQABlock(@"Wrong Simulator; existing QA data must remain isolated.");
        // Raw loopback socket: no proxy, DNS, URL redirect or remote fallback.
        int fd = socket(AF_INET, SOCK_STREAM, 0);
        if (fd < 0) VGQABlock(@"Cannot check local QA readiness.");
        struct timeval timeout = {3, 0};
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
        struct sockaddr_in address = {0}; address.sin_family = AF_INET; address.sin_port = htons(34401);
        inet_pton(AF_INET, "127.0.0.1", &address.sin_addr);
        if (connect(fd, (struct sockaddr *)&address, sizeof(address)) != 0) { close(fd); VGQABlock(@"Start the persistent local QA server first."); }
        const char *request = "GET /ready HTTP/1.0\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n";
        size_t sent = 0, length = strlen(request);
        while (sent < length) { ssize_t n = send(fd, request + sent, length - sent, 0); if (n <= 0) { close(fd); VGQABlock(@"QA readiness request failed."); } sent += n; }
        NSMutableData *response = [NSMutableData data]; char buffer[4096]; ssize_t count;
        while ((count = recv(fd, buffer, sizeof(buffer), 0)) > 0) {
            [response appendBytes:buffer length:(NSUInteger)count];
            if (response.length > 32768) break;
        }
        close(fd);
        NSData *separator = [@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding];
        NSRange range = [response rangeOfData:separator options:0 range:NSMakeRange(0, response.length)];
        NSString *header = [[NSString alloc] initWithData:response encoding:NSUTF8StringEncoding];
        BOOL status = [header hasPrefix:@"HTTP/1.0 200 "] || [header hasPrefix:@"HTTP/1.1 200 "];
        if (count < 0 || !status || range.location == NSNotFound) VGQABlock(@"Local QA is not ready; no cloud fallback.");
        NSData *data = [response subdataWithRange:NSMakeRange(NSMaxRange(range), response.length - NSMaxRange(range))];
        id body = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        BOOL valid = [body isKindOfClass:NSDictionary.class] && environment
            && [body[@"projectId"] isEqual:@"demo-versegarden-deletion-phase1"]
            && [body[@"status"] isEqual:@"ready"]
            && [body[@"simulatorUDID"] isEqual:[NSString stringWithUTF8String:expected]]
            && [body[@"environmentID"] isEqual:[NSString stringWithUTF8String:environment]];
        if (!valid) VGQABlock(@"Unexpected local QA environment.");
        fprintf(stderr, "VerseGarden QA guard passed (dedicated Simulator / local demo only).\n");
    }
}
#endif
