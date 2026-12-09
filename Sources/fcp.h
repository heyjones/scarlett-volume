// SPDX-License-Identifier: GPL-3.0-or-later
// Minimal macOS user-space client for the Focusrite Control Protocol (FCP)
// used by the Scarlett 4th Gen 16i16 / 18i16 / 18i20.
//
// Protocol details come from the Linux FCP driver (sound/usb/fcp.c) and
// fcp-support (https://github.com/geoffreybennett/fcp-support) by
// Geoffrey D. Bennett.
#ifndef FCP_H
#define FCP_H

#include <stdint.h>
#include <stddef.h>

typedef struct fcp_dev fcp_dev;

// Opens the Focusrite Control interface of the first matching device and
// runs the FCP init handshake. Returns NULL on failure (see fcp_last_error).
fcp_dev *fcp_open(uint16_t product_id);
void fcp_close(fcp_dev *d);
const char *fcp_last_error(void);

// Raw command. Returns 0 on success.
int fcp_cmd(fcp_dev *d, uint32_t opcode,
            const void *req, uint16_t req_size,
            void *resp, uint16_t resp_size);

// Reads the device's own settings map (base64 + zlib JSON), decoded.
// Caller frees the returned string. Returns NULL on failure.
char *fcp_devmap_json(fcp_dev *d);

int fcp_data_read(fcp_dev *d, uint32_t offset, uint32_t size, int is_signed, int32_t *value);
int fcp_data_write(fcp_dev *d, uint32_t offset, uint32_t size, int32_t value);
int fcp_data_notify(fcp_dev *d, uint32_t event);

#endif
