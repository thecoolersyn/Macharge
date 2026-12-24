#ifndef POWERUI_BRIDGE_H
#define POWERUI_BRIDGE_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Mirrors the information MacPowerFlow reads from PowerUI's private
/// PowerUISmartChargeClient. Nothing here changes system state.
typedef struct {
    int32_t supported;          // 1 if isMCLSupported, 0 if not, -1 if unavailable
    int32_t enabled;            // 1 if manual charge limit is currently enabled
    int32_t limit;              // current limit percentage (valid when enabled)
    int32_t optimizedEnabled;   // 1 if Optimized Battery Charging / smart charging is on
    int32_t available[10];      // limits accepted by the XPC API (observed: 80..100 step 5)
    int32_t availableCount;
    int32_t errorCode;
    char error[256];
} CMCLStatus;

/// Reads the native Manual Charge Limit state. Returns 0 on success.
int32_t cmcl_get_status(CMCLStatus *out);

/// Returns the NUL-terminated error string embedded in a status result.
const char *cmcl_status_error(const CMCLStatus *status);

/// Sets the native charge limit (80...100) and enables Manual Charge Limit.
/// Verifies the value by reading it back. Returns 0 on success.
int32_t cmcl_set_limit(int32_t limit, char *errbuf, size_t errlen);

/// Disables Manual Charge Limit (back to Apple's automatic behavior).
/// Verifies the state by reading it back. Returns 0 on success.
int32_t cmcl_disable(char *errbuf, size_t errlen);

#ifdef __cplusplus
}
#endif

#endif
