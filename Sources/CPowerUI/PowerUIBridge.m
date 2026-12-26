#import "PowerUIBridge.h"

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <string.h>
#import <unistd.h>

const char *cmcl_status_error(const CMCLStatus *status) {
    if (status == NULL) return "";
    return status->error;
}

// PowerUI is a private framework hosted in the dyld shared cache on macOS 27.
// The class and selectors below were verified at runtime on macOS 27.2.1
// (26B131, Mac14,7). All calls are read/act through Apple's own PowerUIAgent;
// this bridge never writes preferences or SMC keys.

static void SetError(char *buf, size_t len, NSString *message) {
    if (buf == NULL || len == 0) return;
    const char *utf8 = message.UTF8String ?: "unknown error";
    strlcpy(buf, utf8, len);
}

static void CopyNSError(NSError *error, char *buf, size_t len) {
    if (buf == NULL || len == 0) return;
    if (error == nil) {
        buf[0] = '\0';
        return;
    }
    NSString *text = [NSString stringWithFormat:@"%@ (%@ %ld)", error.localizedDescription ?: @"error",
                      error.domain ?: @"unknown", (long)error.code];
    SetError(buf, len, text);
}

static Class LoadClientClass(void) {
    static Class clientClass = Nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/Versions/A/PowerUI", RTLD_NOW);
        if (handle == NULL) {
            handle = dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_NOW);
        }
        if (handle != NULL) {
            clientClass = NSClassFromString(@"PowerUISmartChargeClient");
        }
    });
    return clientClass;
}

// One client per process: reusing it keeps requests ordered through PowerUIAgent.
// Creating a fresh client for each pulse let a close request overtake the open
// request and occasionally left charging on for an extra charger step.
static id SharedClient(char *errbuf, size_t errlen) {
    static id client = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class cls = LoadClientClass();
        if (cls == Nil) return;
        SEL allocSel = sel_registerName("alloc");
        SEL initSel = sel_registerName("initWithClientName:");
        if (![cls respondsToSelector:allocSel] || ![cls instancesRespondToSelector:initSel]) return;
        id allocated = ((id (*)(id, SEL))objc_msgSend)((id)cls, allocSel);
        if (allocated == nil) return;
        client = ((id (*)(id, SEL, NSString *))objc_msgSend)(allocated, initSel, @"com.macharge.macpowerflow");
    });
    if (client == nil) {
        Class cls = LoadClientClass();
        if (cls == Nil) {
            SetError(errbuf, errlen, @"PowerUI.framework / PowerUISmartChargeClient is unavailable");
        } else if (![cls instancesRespondToSelector:sel_registerName("initWithClientName:")]) {
            SetError(errbuf, errlen, @"PowerUISmartChargeClient interface changed (initWithClientName:)");
        } else {
            SetError(errbuf, errlen, @"PowerUISmartChargeClient initialization failed");
        }
    }
    return client;
}

static BOOL HasSelector(id object, const char *name) {
    return [object respondsToSelector:sel_registerName(name)];
}

static int32_t ReadLimit(id client, int32_t *limitOut, char *errbuf, size_t errlen) {
    if (!HasSelector(client, "getMCLLimitWithError:")) {
        SetError(errbuf, errlen, @"PowerUISmartChargeClient.getMCLLimitWithError: missing");
        return -1;
    }
    NSError *error = nil;
    unsigned char limit = ((unsigned char (*)(id, SEL, NSError **))objc_msgSend)(
        client, sel_registerName("getMCLLimitWithError:"), &error);
    if (error != nil) {
        CopyNSError(error, errbuf, errlen);
        return -1;
    }
    if (limitOut != NULL) *limitOut = (int32_t)limit;
    return 0;
}

static int32_t ReadEnabled(id client, int32_t *enabledOut, char *errbuf, size_t errlen) {
    if (!HasSelector(client, "isMCLCurrentlyEnabled:")) {
        SetError(errbuf, errlen, @"PowerUISmartChargeClient.isMCLCurrentlyEnabled: missing");
        return -1;
    }
    NSError *error = nil;
    unsigned long long enabled = ((unsigned long long (*)(id, SEL, NSError **))objc_msgSend)(
        client, sel_registerName("isMCLCurrentlyEnabled:"), &error);
    if (error != nil) {
        CopyNSError(error, errbuf, errlen);
        return -1;
    }
    if (enabledOut != NULL) *enabledOut = enabled != 0 ? 1 : 0;
    return 0;
}

int32_t cmcl_get_status(CMCLStatus *out) {
    if (out == NULL) return -1;
    memset(out, 0, sizeof(*out));
    out->supported = -1;

    @autoreleasepool {
        char err[256] = {0};
        id client = SharedClient(err, sizeof(err));
        if (client == nil) {
            SetError(out->error, sizeof(out->error), [NSString stringWithUTF8String:err]);
            return -1;
        }

        if (HasSelector(client, "isMCLSupported")) {
            BOOL supported = ((BOOL (*)(id, SEL))objc_msgSend)(client, sel_registerName("isMCLSupported"));
            out->supported = supported ? 1 : 0;
        } else {
            SetError(out->error, sizeof(out->error), @"isMCLSupported missing");
            out->errorCode = -1;
            return -1;
        }

        if (out->supported == 0) {
            return 0;
        }

        int32_t limit = 0;
        if (ReadLimit(client, &limit, err, sizeof(err)) != 0) {
            SetError(out->error, sizeof(out->error), [NSString stringWithUTF8String:err]);
            out->errorCode = -1;
            return -1;
        }
        int32_t enabled = 0;
        if (ReadEnabled(client, &enabled, err, sizeof(err)) != 0) {
            SetError(out->error, sizeof(out->error), [NSString stringWithUTF8String:err]);
            out->errorCode = -1;
            return -1;
        }
        out->limit = limit;
        out->enabled = enabled;

        if (HasSelector(client, "isSmartChargingCurrentlyEnabled:")) {
            NSError *error = nil;
            unsigned long long optimized = ((unsigned long long (*)(id, SEL, NSError **))objc_msgSend)(
                client, sel_registerName("isSmartChargingCurrentlyEnabled:"), &error);
            if (error == nil) out->optimizedEnabled = optimized != 0 ? 1 : 0;
        }

        if (HasSelector(client, "availableChargeLimitsWithError:")) {
            NSError *error = nil;
            id array = ((id (*)(id, SEL, NSError **))objc_msgSend)(
                client, sel_registerName("availableChargeLimitsWithError:"), &error);
            if (error == nil && [array isKindOfClass:[NSArray class]]) {
                for (id value in (NSArray *)array) {
                    if ([value isKindOfClass:[NSNumber class]] && out->availableCount < 10) {
                        out->available[out->availableCount++] = [(NSNumber *)value intValue];
                    }
                }
            }
        }
        if (out->availableCount == 0) {
            const int32_t defaults[] = {80, 85, 90, 95, 100};
            for (size_t i = 0; i < sizeof(defaults) / sizeof(defaults[0]); i++) {
                out->available[out->availableCount++] = defaults[i];
            }
        }
        return 0;
    }
}

int32_t cmcl_set_limit(int32_t limit, char *errbuf, size_t errlen) {
    if (limit < 80 || limit > 100) {
        SetError(errbuf, errlen, @"PowerUI's charge-limit API accepts 80 through 100 only");
        return -1;
    }
    @autoreleasepool {
        id client = SharedClient(errbuf, errlen);
        if (client == nil) return -1;
        if (!HasSelector(client, "setMCLLimit:error:")) {
            SetError(errbuf, errlen, @"PowerUISmartChargeClient.setMCLLimit:error: missing");
            return -1;
        }
        NSError *error = nil;
        BOOL ok = ((BOOL (*)(id, SEL, unsigned char, NSError **))objc_msgSend)(
            client, sel_registerName("setMCLLimit:error:"), (unsigned char)limit, &error);
        if (!ok || error != nil) {
            CopyNSError(error, errbuf, errlen);
            if (errbuf != NULL && errlen > 0 && errbuf[0] == '\0') {
                SetError(errbuf, errlen, @"setMCLLimit was rejected");
            }
            return -1;
        }

        int32_t enabled = 0;
        if (ReadEnabled(client, &enabled, errbuf, errlen) != 0) return -1;
        // PowerUI treats limit 100 as "no manual hold" and disables MCL itself.
        // Re-enabling it in that case restores the old limit and makes the 100%
        // readback loop fail, so only call enableMCL for 80...99.
        if (!enabled && limit != 100) {
            if (!HasSelector(client, "enableMCL:")) {
                SetError(errbuf, errlen, @"PowerUISmartChargeClient.enableMCL: missing");
                return -1;
            }
            error = nil;
            BOOL enabledOK = ((BOOL (*)(id, SEL, NSError **))objc_msgSend)(
                client, sel_registerName("enableMCL:"), &error);
            if (!enabledOK || error != nil) {
                CopyNSError(error, errbuf, errlen);
                return -1;
            }
        }

        // PowerUIAgent applies the change asynchronously; wait briefly and verify.
        for (int attempt = 0; attempt < 12; attempt++) {
            usleep(attempt == 0 ? 20000 : 80000);
            int32_t actualLimit = 0;
            int32_t actualEnabled = 0;
            if (ReadLimit(client, &actualLimit, errbuf, errlen) != 0) return -1;
            if (ReadEnabled(client, &actualEnabled, errbuf, errlen) != 0) return -1;
            if (limit == 100) {
                if (actualLimit == 100 || actualEnabled == 0) return 0;
            } else if (actualEnabled && actualLimit == limit) {
                return 0;
            }
        }
        SetError(errbuf, errlen, [NSString stringWithFormat:@"PowerUIAgent did not confirm limit %d", limit]);
        return -1;
    }
}

int32_t cmcl_disable(char *errbuf, size_t errlen) {
    @autoreleasepool {
        id client = SharedClient(errbuf, errlen);
        if (client == nil) return -1;
        if (!HasSelector(client, "disableMCL:")) {
            SetError(errbuf, errlen, @"PowerUISmartChargeClient.disableMCL: missing");
            return -1;
        }
        NSError *error = nil;
        BOOL ok = ((BOOL (*)(id, SEL, NSError **))objc_msgSend)(
            client, sel_registerName("disableMCL:"), &error);
        if (!ok || error != nil) {
            CopyNSError(error, errbuf, errlen);
            return -1;
        }
        for (int attempt = 0; attempt < 10; attempt++) {
            usleep(100000);
            int32_t enabled = 0;
            if (ReadEnabled(client, &enabled, errbuf, errlen) != 0) return -1;
            if (!enabled) return 0;
        }
        SetError(errbuf, errlen, @"PowerUIAgent still reports the manual charge limit enabled");
        return -1;
    }
}
