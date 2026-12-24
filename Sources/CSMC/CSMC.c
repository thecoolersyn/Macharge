#include "CSMC.h"

#include <IOKit/IOKitLib.h>
#include <CoreFoundation/CoreFoundation.h>
#include <string.h>
#include <stdio.h>

// Layout of the AppleSMC user-client parameter block (80 bytes), matching the
// kernel's struct. Kept in C so the field offsets are the compiler's, not Swift's.
typedef struct {
    uint8_t major;
    uint8_t minor;
    uint8_t build;
    uint8_t reserved;
    uint16_t release;
} SMCVersion;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCPLimitData;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} SMCKeyInfoData;

typedef struct {
    uint32_t key;
    SMCVersion vers;
    SMCPLimitData pLimitData;
    SMCKeyInfoData keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCParamStruct;

_Static_assert(sizeof(SMCParamStruct) == 80, "AppleSMC parameter block must be 80 bytes");

enum {
    kSMCSelectorHandleYPCEvent = 2,
    kSMCUserClientOpen = 0,
    kSMCUserClientClose = 1,
    kSMCCommandReadBytes = 5,
    kSMCCommandWriteBytes = 6,
    kSMCCommandReadKeyInfo = 9,
};

static uint32_t fourCC(const char *key) {
    return ((uint32_t)(uint8_t)key[0] << 24) |
           ((uint32_t)(uint8_t)key[1] << 16) |
           ((uint32_t)(uint8_t)key[2] << 8) |
           (uint32_t)(uint8_t)key[3];
}

static int32_t smcCall(io_connect_t conn, SMCParamStruct *input, SMCParamStruct *output) {
    size_t outputSize = sizeof(*output);
    memset(output, 0, sizeof(*output));
    kern_return_t kr = IOConnectCallStructMethod(
        conn, kSMCSelectorHandleYPCEvent, input, sizeof(*input), output, &outputSize);
    if (kr != KERN_SUCCESS) {
        // Preserve the kernel return in the low 32 bits; callers treat it as failure.
        return (int32_t)kr;
    }
    if (output->result != 0) {
        return (int32_t)output->result;
    }
    return 0;
}

static int32_t keyInfo(io_connect_t conn, const char *key, SMCKeyInfoData *info) {
    SMCParamStruct input;
    SMCParamStruct output;
    memset(&input, 0, sizeof(input));
    input.key = fourCC(key);
    input.data8 = kSMCCommandReadKeyInfo;
    int32_t rc = smcCall(conn, &input, &output);
    if (rc != 0) {
        return rc;
    }
    *info = output.keyInfo;
    return info->dataSize > 0 ? 0 : -1;
}

uint32_t csmc_open(void) {
    io_service_t service = IOServiceGetMatchingService(
        kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (service == IO_OBJECT_NULL) {
        return 0;
    }

    io_connect_t conn = 0;
    // Type 1 is the modern Apple Silicon user client. Try type 0 as a fallback.
    kern_return_t kr = IOServiceOpen(service, mach_task_self(), 1, &conn);
    bool openedType1 = (kr == KERN_SUCCESS);
    if (!openedType1) {
        conn = 0;
        kr = IOServiceOpen(service, mach_task_self(), 0, &conn);
    }
    IOObjectRelease(service);
    if (kr != KERN_SUCCESS || conn == 0) {
        return 0;
    }
    if (openedType1) {
        (void)IOConnectCallMethod(conn, kSMCUserClientOpen, NULL, 0, NULL, 0, NULL, NULL, NULL, NULL);
    }
    return (uint32_t)conn;
}

void csmc_close(uint32_t connection) {
    if (connection == 0) {
        return;
    }
    io_connect_t conn = (io_connect_t)connection;
    (void)IOConnectCallMethod(conn, kSMCUserClientClose, NULL, 0, NULL, 0, NULL, NULL, NULL, NULL);
    IOServiceClose(conn);
}

int32_t csmc_read(uint32_t connection, const char *key, CSMCValue *out) {
    if (out == NULL) {
        return -1;
    }
    memset(out, 0, sizeof(*out));
    if (connection == 0 || key == NULL || strlen(key) != 4) {
        out->status = -1;
        return -1;
    }

    io_connect_t conn = (io_connect_t)connection;
    SMCKeyInfoData info;
    memset(&info, 0, sizeof(info));
    int32_t rc = keyInfo(conn, key, &info);
    if (rc != 0 || info.dataSize == 0 || info.dataSize > 32) {
        out->status = rc != 0 ? rc : -1;
        return out->status;
    }

    SMCParamStruct input;
    SMCParamStruct output;
    memset(&input, 0, sizeof(input));
    input.key = fourCC(key);
    input.data8 = kSMCCommandReadBytes;
    input.keyInfo.dataSize = info.dataSize;
    rc = smcCall(conn, &input, &output);
    if (rc != 0) {
        out->status = rc;
        return rc;
    }

    out->status = 0;
    out->present = 1;
    out->dataSize = info.dataSize;
    out->dataType = info.dataType;
    out->dataAttributes = info.dataAttributes;
    memcpy(out->bytes, output.bytes, info.dataSize);
    return 0;
}

int32_t csmc_write(uint32_t connection, const char *key, const uint8_t *bytes, uint32_t size) {
    if (connection == 0 || key == NULL || bytes == NULL || strlen(key) != 4 || size == 0 || size > 32) {
        return -1;
    }
    io_connect_t conn = (io_connect_t)connection;
    SMCKeyInfoData info;
    int32_t rc = keyInfo(conn, key, &info);
    if (rc != 0) {
        return rc;
    }
    if (info.dataSize != size) {
        return -2;
    }

    SMCParamStruct input;
    SMCParamStruct output;
    memset(&input, 0, sizeof(input));
    input.key = fourCC(key);
    input.data8 = kSMCCommandWriteBytes;
    input.keyInfo.dataSize = info.dataSize;
    memcpy(input.bytes, bytes, size);
    return smcCall(conn, &input, &output);
}

const char *csmc_status_string(int32_t status) {
    switch ((uint32_t)status) {
        case 0: return "ok";
        case 0x84: return "key not found";
        case 0xe00002c1: return "not privileged";
        case 0xe00002c7: return "unsupported";
        case 0xe00002bc: return "general IOKit error";
        case 0xe00002e2: return "not permitted";
        case 0xffffffff: return "invalid argument";
        default: return "SMC error";
    }
}

int32_t csmc_key_count(uint32_t connection, uint32_t *count) {
    if (connection == 0 || count == NULL) {
        return -1;
    }
    CSMCValue value;
    if (csmc_read(connection, "#KEY", &value) != 0 || value.dataSize < 4) {
        return -1;
    }
    *count = ((uint32_t)value.bytes[0] << 24) |
             ((uint32_t)value.bytes[1] << 16) |
             ((uint32_t)value.bytes[2] << 8) |
             (uint32_t)value.bytes[3];
    return 0;
}

int32_t csmc_key_at(uint32_t connection, uint32_t index, char *keyOut) {
    if (connection == 0 || keyOut == NULL) {
        return -1;
    }
    io_connect_t conn = (io_connect_t)connection;
    SMCParamStruct input;
    SMCParamStruct output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));
    // Selector 8 enumerates key indices in the SMC key table; the output key field
    // carries the key name at that index.
    input.data8 = 8;
    input.data32 = index;
    int32_t rc = smcCall(conn, &input, &output);
    if (rc != 0) {
        return rc;
    }
    uint32_t key = output.key;
    keyOut[0] = (char)((key >> 24) & 0xff);
    keyOut[1] = (char)((key >> 16) & 0xff);
    keyOut[2] = (char)((key >> 8) & 0xff);
    keyOut[3] = (char)(key & 0xff);
    keyOut[4] = '\0';
    return 0;
}

// MARK: - Apple Silicon HID temperature sensors (NAND/SSD, PMU, gas gauge)

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef matching);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef client);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int64_t type, int32_t options, int64_t timestamp);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef property);
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

#define CSMC_HID_TEMP_EVENT_TYPE 15

int32_t csmc_hid_temperatures(double *values, char *names, int32_t maxCount) {
    if (values == NULL || names == NULL || maxCount <= 0) {
        return -1;
    }
    static IOHIDEventSystemClientRef client = NULL;
    if (client == NULL) {
        client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
        if (client == NULL) {
            return -1;
        }
        int page = 0xff00;
        int usage = 5;
        CFNumberRef pageNumber = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &page);
        CFNumberRef usageNumber = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
        const void *keys[2] = { CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") };
        const void *vals[2] = { pageNumber, usageNumber };
        CFDictionaryRef matching = CFDictionaryCreate(
            kCFAllocatorDefault, keys, vals, 2,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        if (matching != NULL) {
            IOHIDEventSystemClientSetMatching(client, matching);
            CFRelease(matching);
        }
        if (pageNumber != NULL) CFRelease(pageNumber);
        if (usageNumber != NULL) CFRelease(usageNumber);
    }

    CFArrayRef services = IOHIDEventSystemClientCopyServices(client);
    if (services == NULL) {
        return 0;
    }
    int32_t count = 0;
    CFIndex serviceCount = CFArrayGetCount(services);
    for (CFIndex i = 0; i < serviceCount && count < maxCount; i++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
        CFTypeRef nameRef = IOHIDServiceClientCopyProperty(service, CFSTR("Product"));
        if (nameRef == NULL) {
            continue;
        }
        char nameBuffer[128] = {0};
        if (CFGetTypeID(nameRef) == CFStringGetTypeID()) {
            CFStringGetCString((CFStringRef)nameRef, nameBuffer, sizeof(nameBuffer), kCFStringEncodingUTF8);
        }
        IOHIDEventRef event = IOHIDServiceClientCopyEvent(service, CSMC_HID_TEMP_EVENT_TYPE, 0, 0);
        if (event != NULL) {
            double value = IOHIDEventGetFloatValue(event, CSMC_HID_TEMP_EVENT_TYPE << 16);
            if (nameBuffer[0] != '\0' && value > 0.0 && value < 130.0) {
                strlcpy(names + (size_t)count * 64, nameBuffer, 64);
                values[count] = value;
                count++;
            }
            CFRelease(event);
        }
        CFRelease(nameRef);
    }
    CFRelease(services);
    return count;
}
