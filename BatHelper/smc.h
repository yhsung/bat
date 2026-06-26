// BatHelper/smc.h
#pragma once
#include <IOKit/IOKitLib.h>
#include <stdint.h>

// Apple Silicon SMC keys — verify on target hardware against open-source reference:
// https://github.com/actuallymentor/battery (MIT)
#define SMC_KEY_CHARGE_LIMIT   "BCLM"  // Battery Charge Level Max (uint8, 0-100)
#define SMC_KEY_CHARGE_INHIBIT "CH0B"  // Charge inhibit (uint8: 0=allow, 1=inhibit)

kern_return_t smc_open(io_connect_t *conn);
kern_return_t smc_close(io_connect_t conn);
kern_return_t smc_write_uint8(io_connect_t conn, const char *key, uint8_t value);
kern_return_t smc_read_uint8(io_connect_t conn, const char *key, uint8_t *out_value);
