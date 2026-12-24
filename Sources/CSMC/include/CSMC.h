#ifndef CSMC_H
#define CSMC_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Result of reading one AppleSMC key.
typedef struct {
    /// 0 on success; otherwise a kern_return_t or SMC result byte.
    int32_t status;
    /// 1 when the key exists and has a non-zero data size.
    uint8_t present;
    uint32_t dataSize;
    /// FourCC data type, big-endian byte order as reported by the SMC (e.g. 'flt ').
    uint32_t dataType;
    uint8_t dataAttributes;
    uint8_t bytes[32];
} CSMCValue;

/// Opens the AppleSMC user client. Returns a non-zero connection handle on success.
/// Reading works without root on an unsandboxed process. Writing needs root.
uint32_t csmc_open(void);

void csmc_close(uint32_t connection);

/// Reads key info and, when present, the key's bytes.
/// Returns 0 on success. Missing/hollow keys return a non-zero status and present = 0.
int32_t csmc_read(uint32_t connection, const char *key, CSMCValue *out);

/// Writes exactly `size` bytes to `key`. Returns 0 on success.
int32_t csmc_write(uint32_t connection, const char *key, const uint8_t *bytes, uint32_t size);

/// Human-readable name of an SMC return code (static string, do not free).
const char *csmc_status_string(int32_t status);

/// Number of keys in the AppleSMC key table (reads `#KEY`). Returns 0 on failure.
int32_t csmc_key_count(uint32_t connection, uint32_t *count);

/// Copies the four-character key name at `index` (0-based) into `keyOut`
/// (must hold at least 5 bytes). Returns 0 on success.
int32_t csmc_key_at(uint32_t connection, uint32_t index, char *keyOut);

/// Reads Apple Silicon HID temperature sensors (page 0xff00 usage 5), including
/// NAND/SSD and PMU sensors that are not in the SMC key table.
/// `names` must point to maxCount * 64 bytes; each entry is a NUL-terminated name.
/// Returns the number of sensors written, or a negative value on failure.
int32_t csmc_hid_temperatures(double *values, char *names, int32_t maxCount);

#ifdef __cplusplus
}
#endif

#endif
