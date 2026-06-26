// BatHelper/smc.c
// Based on the public AppleSMC IOUserClient interface used by osx-cpu-temp,
// smctemp, and related tools (all MIT/BSD licensed).
#include "smc.h"
#include <IOKit/IOKitLib.h>
#include <string.h>
#include <mach/mach.h>

// AppleSMC IOUserClient method selector
#define SMC_INDEX            2
// SMC command codes sent in the data8 field
#define SMC_CMD_READ_KEYINFO 9
#define SMC_CMD_READ_BYTES   5
#define SMC_CMD_WRITE_BYTES  6

typedef struct {
    uint8_t  major;
    uint8_t  minor;
    uint8_t  build;
    uint8_t  reserved;
    uint16_t release;
} __attribute__((packed)) SMCVersion;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} __attribute__((packed)) SMCPLimitData;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t  dataAttributes;
} __attribute__((packed)) SMCKeyInfoData;

typedef struct {
    uint32_t       key;
    SMCVersion     vers;
    uint8_t        _pad1[2];
    SMCPLimitData  pLimitData;
    SMCKeyInfoData keyInfo;
    uint8_t        result;
    uint8_t        status;
    uint8_t        data8;
    uint8_t        _pad2;
    uint32_t       data32;
    uint8_t        bytes[32];
} __attribute__((packed)) SMCParamStruct;

// Convert 4-char string to big-endian uint32
static uint32_t key4cc(const char *k) {
    return ((uint32_t)(uint8_t)k[0] << 24) |
           ((uint32_t)(uint8_t)k[1] << 16) |
           ((uint32_t)(uint8_t)k[2] <<  8) |
            (uint32_t)(uint8_t)k[3];
}

static kern_return_t smc_call(io_connect_t conn,
                               SMCParamStruct *in, SMCParamStruct *out) {
    size_t n = sizeof(SMCParamStruct);
    return IOConnectCallStructMethod(conn, SMC_INDEX, in, n, out, &n);
}

kern_return_t smc_open(io_connect_t *conn) {
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault,
                           IOServiceMatching("AppleSMC"));
    if (svc == IO_OBJECT_NULL) return kIOReturnNotFound;
    kern_return_t r = IOServiceOpen(svc, mach_task_self(), 0, conn);
    IOObjectRelease(svc);
    return r;
}

kern_return_t smc_close(io_connect_t conn) {
    return IOServiceClose(conn);
}

static kern_return_t key_info(io_connect_t conn, uint32_t key,
                               SMCKeyInfoData *info) {
    SMCParamStruct in = {0}, out = {0};
    in.key  = key;
    in.data8 = SMC_CMD_READ_KEYINFO;
    kern_return_t r = smc_call(conn, &in, &out);
    if (r == kIOReturnSuccess) *info = out.keyInfo;
    return r;
}

kern_return_t smc_read_uint8(io_connect_t conn, const char *key,
                              uint8_t *out_value) {
    uint32_t k = key4cc(key);
    SMCKeyInfoData info;
    kern_return_t r = key_info(conn, k, &info);
    if (r != kIOReturnSuccess) return r;

    SMCParamStruct in = {0}, out = {0};
    in.key            = k;
    in.data8          = SMC_CMD_READ_BYTES;
    in.keyInfo.dataSize = info.dataSize;
    r = smc_call(conn, &in, &out);
    if (r == kIOReturnSuccess) *out_value = out.bytes[0];
    return r;
}

kern_return_t smc_write_uint8(io_connect_t conn, const char *key,
                               uint8_t value) {
    uint32_t k = key4cc(key);
    SMCKeyInfoData info;
    kern_return_t r = key_info(conn, k, &info);
    if (r != kIOReturnSuccess) return r;

    SMCParamStruct in = {0}, out = {0};
    in.key              = k;
    in.data8            = SMC_CMD_WRITE_BYTES;
    in.keyInfo.dataSize = info.dataSize;
    in.bytes[0]         = value;
    return smc_call(conn, &in, &out);
}
