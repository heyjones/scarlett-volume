// SPDX-License-Identifier: GPL-3.0-or-later
// See fcp.h. macOS IOKit transport for the Focusrite Control Protocol.
#include "fcp.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <unistd.h>
#include <zlib.h>

#define FOCUSRITE_VID 0x1235

#define FCP_USB_REQ_STEP0  0
#define FCP_USB_REQ_CMD_TX 2
#define FCP_USB_REQ_CMD_RX 3

#define FCP_OPCODE_INIT_1       0x000
#define FCP_OPCODE_INIT_2       0x002
#define FCP_OPCODE_DATA_READ    (0x800 << 12 | 0x000)
#define FCP_OPCODE_DATA_WRITE   (0x800 << 12 | 0x001)
#define FCP_OPCODE_DATA_NOTIFY  (0x800 << 12 | 0x002)
#define FCP_OPCODE_DEVMAP_INFO  (0x800 << 12 | 0x00c)
#define FCP_OPCODE_DEVMAP_READ  (0x800 << 12 | 0x00d)

#define FCP_STEP0_SIZE 24
#define FCP_STEP2_SIZE 84
#define FCP_DEVMAP_BLOCK_SIZE 1024
#define FCP_NOTIFY_ACK 1

typedef IOUSBInterfaceInterface942 **Intf;

struct fcp_dev {
  Intf intf;
  uint8_t interface_number;
  uint8_t int_pipe;  // interrupt IN pipe ref, 0 if none
  uint16_t seq;
};

#pragma pack(push, 1)
typedef struct {
  uint32_t opcode;
  uint16_t size;
  uint16_t seq;
  uint32_t error;
  uint32_t pad;
  uint8_t data[];
} fcp_packet;
#pragma pack(pop)

static char g_err[256];
const char *fcp_last_error(void) { return g_err; }
static void set_err(const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(g_err, sizeof g_err, fmt, ap);
  va_end(ap);
}

static IOReturn ctrl(fcp_dev *d, uint8_t type, uint8_t req, void *buf,
                     uint16_t len, uint32_t *done) {
  IOUSBDevRequestTO r = {0};
  r.bmRequestType = type;
  r.bRequest = req;
  r.wValue = 0;
  r.wIndex = d->interface_number;
  r.wLength = len;
  r.pData = buf;
  r.noDataTimeout = 1000;
  r.completionTimeout = 2000;
  IOReturn kr = (*d->intf)->ControlRequestTO(d->intf, 0, &r);
  if (done) *done = r.wLenDone;
  return kr;
}

// Wait for the device to acknowledge a command on the interrupt endpoint.
static void wait_ack(fcp_dev *d) {
  if (!d->int_pipe) {
    usleep(5000);
    return;
  }
  for (int i = 0; i < 20; i++) {
    uint8_t buf[8] = {0};
    UInt32 n = sizeof buf;
    IOReturn kr = (*d->intf)->ReadPipeTO(d->intf, d->int_pipe, buf, &n, 0, 1000);
    if (kr != kIOReturnSuccess) {
      (*d->intf)->ClearPipeStallBothEnds(d->intf, d->int_pipe);
      return;  // fall through and try to read the response anyway
    }
    uint32_t v = buf[0] | buf[1] << 8 | buf[2] << 16 | (uint32_t)buf[3] << 24;
    if (v & FCP_NOTIFY_ACK) return;
  }
}

int fcp_cmd(fcp_dev *d, uint32_t opcode, const void *req, uint16_t req_size,
            void *resp, uint16_t resp_size) {
  size_t tx_len = sizeof(fcp_packet) + req_size;
  size_t rx_len = sizeof(fcp_packet) + resp_size;
  fcp_packet *tx = calloc(1, tx_len);
  fcp_packet *rx = calloc(1, rx_len);
  int ret = -1;

  tx->opcode = opcode;  // little-endian host
  tx->size = req_size;
  tx->seq = d->seq++;
  if (req_size) memcpy(tx->data, req, req_size);

  IOReturn kr;
  uint32_t done = 0;
  for (int retry = 0;; retry++) {
    kr = ctrl(d, 0x21, FCP_USB_REQ_CMD_TX, tx, (uint16_t)tx_len, &done);
    if (kr == kIOReturnSuccess || retry >= 5) break;
    usleep(1000 << retry);
  }
  if (kr != kIOReturnSuccess || done != tx_len) {
    set_err("FCP %08x send failed: 0x%x", opcode, kr);
    goto out;
  }

  wait_ack(d);

  kr = ctrl(d, 0xA1, FCP_USB_REQ_CMD_RX, rx, (uint16_t)rx_len, &done);
  if (kr != kIOReturnSuccess) {
    set_err("FCP %08x receive failed: 0x%x", opcode, kr);
    goto out;
  }
  if (done < sizeof(fcp_packet)) { set_err("FCP %08x short response", opcode); goto out; }
  if (rx->seq != tx->seq) { set_err("FCP %08x seq mismatch %u/%u", opcode, tx->seq, rx->seq); goto out; }
  if (rx->opcode != opcode) { set_err("FCP %08x opcode mismatch %08x", opcode, rx->opcode); goto out; }
  if (rx->error) { set_err("FCP %08x device error %u", opcode, rx->error); goto out; }
  if (done != rx_len || rx->size != resp_size) {
    set_err("FCP %08x size mismatch %u/%zu", opcode, done, rx_len);
    goto out;
  }
  if (resp_size) memcpy(resp, rx->data, resp_size);
  ret = 0;
out:
  free(tx);
  free(rx);
  return ret;
}

static int int_prop(io_service_t s, CFStringRef key) {
  int v = -1;
  CFTypeRef r = IORegistryEntryCreateCFProperty(s, key, NULL, 0);
  if (r) {
    if (CFGetTypeID(r) == CFNumberGetTypeID()) CFNumberGetValue(r, kCFNumberIntType, &v);
    CFRelease(r);
  }
  return v;
}

// Finds the vendor-specific (class 255) "Focusrite Control" interface.
static io_service_t find_interface(uint16_t pid) {
  io_iterator_t it;
  if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostInterface"), &it))
    return 0;
  io_service_t s, found = 0;
  while (!found && (s = IOIteratorNext(it))) {
    if (int_prop(s, CFSTR("idVendor")) == FOCUSRITE_VID &&
        int_prop(s, CFSTR("idProduct")) == pid &&
        int_prop(s, CFSTR("bInterfaceClass")) == 255)
      found = s;
    else
      IOObjectRelease(s);
  }
  IOObjectRelease(it);
  return found;
}

fcp_dev *fcp_open(uint16_t pid) {
  io_service_t svc = find_interface(pid);
  if (!svc) { set_err("Scarlett control interface not found"); return NULL; }

  IOCFPlugInInterface **plug = NULL;
  SInt32 score;
  kern_return_t kr = IOCreatePlugInInterfaceForService(
      svc, kIOUSBInterfaceUserClientTypeID, kIOCFPlugInInterfaceID, &plug, &score);
  IOObjectRelease(svc);
  if (kr || !plug) { set_err("Cannot create USB plugin: 0x%x", kr); return NULL; }

  Intf intf = NULL;
  (*plug)->QueryInterface(plug, CFUUIDGetUUIDBytes(kIOUSBInterfaceInterfaceID942), (LPVOID *)&intf);
  (*plug)->Release(plug);
  if (!intf) { set_err("Cannot get USB interface"); return NULL; }

  kr = (*intf)->USBInterfaceOpen(intf);
  if (kr) {
    if (kr == kIOReturnExclusiveAccess)
      set_err("Focusrite Control 2 is open. Quit it to use the volume keys.");
    else
      set_err("Cannot open the Focusrite Control interface (0x%x)", kr);
    (*intf)->Release(intf);
    return NULL;
  }

  fcp_dev *d = calloc(1, sizeof *d);
  d->intf = intf;
  (*intf)->GetInterfaceNumber(intf, &d->interface_number);

  UInt8 n = 0;
  (*intf)->GetNumEndpoints(intf, &n);
  for (UInt8 i = 1; i <= n; i++) {
    UInt8 dir, num, type, interval;
    UInt16 mps;
    if ((*intf)->GetPipeProperties(intf, i, &dir, &num, &type, &mps, &interval) == 0 &&
        dir == kUSBIn && type == kUSBInterrupt) {
      d->int_pipe = i;
      break;
    }
  }

  // Init handshake: step 0, then INIT_1 / INIT_2 with sequence reset.
  uint8_t step0[FCP_STEP0_SIZE];
  uint32_t done = 0;
  if (ctrl(d, 0xA1, FCP_USB_REQ_STEP0, step0, sizeof step0, &done) || done != sizeof step0) {
    set_err("FCP init step 0 failed");
    fcp_close(d);
    return NULL;
  }
  d->seq = 0;
  uint8_t step2[FCP_STEP2_SIZE];
  if (fcp_cmd(d, FCP_OPCODE_INIT_1, NULL, 0, NULL, 0) ||
      fcp_cmd(d, FCP_OPCODE_INIT_2, NULL, 0, step2, sizeof step2)) {
    fcp_close(d);
    return NULL;
  }
  return d;
}

void fcp_close(fcp_dev *d) {
  if (!d) return;
  (*d->intf)->USBInterfaceClose(d->intf);
  (*d->intf)->Release(d->intf);
  free(d);
}

int fcp_data_read(fcp_dev *d, uint32_t offset, uint32_t size, int is_signed, int32_t *value) {
  uint32_t req[2] = {offset, size};
  uint32_t resp = 0;
  if (size != 1 && size != 2 && size != 4) { set_err("bad size"); return -1; }
  if (fcp_cmd(d, FCP_OPCODE_DATA_READ, req, sizeof req, &resp, (uint16_t)size)) return -1;
  if (is_signed)
    *value = size == 1 ? (int8_t)resp : size == 2 ? (int16_t)resp : (int32_t)resp;
  else
    *value = (int32_t)resp;
  return 0;
}

int fcp_data_write(fcp_dev *d, uint32_t offset, uint32_t size, int32_t value) {
  uint32_t req[3] = {offset, size, (uint32_t)value};
  if (size != 1 && size != 2 && size != 4) { set_err("bad size"); return -1; }
  return fcp_cmd(d, FCP_OPCODE_DATA_WRITE, req, (uint16_t)(8 + size), NULL, 0);
}

int fcp_data_notify(fcp_dev *d, uint32_t event) {
  return fcp_cmd(d, FCP_OPCODE_DATA_NOTIFY, &event, sizeof event, NULL, 0);
}

static int b64val(char c) {
  if (c >= 'A' && c <= 'Z') return c - 'A';
  if (c >= 'a' && c <= 'z') return c - 'a' + 26;
  if (c >= '0' && c <= '9') return c - '0' + 52;
  if (c == '+') return 62;
  if (c == '/') return 63;
  return -1;
}

char *fcp_devmap_json(fcp_dev *d) {
  uint16_t info[2] = {0};
  if (fcp_cmd(d, FCP_OPCODE_DEVMAP_INFO, NULL, 0, info, sizeof info)) return NULL;
  int size = info[1];
  char *enc = calloc(size + 1, 1);
  for (int off = 0; off < size; off += FCP_DEVMAP_BLOCK_SIZE) {
    uint32_t block = off / FCP_DEVMAP_BLOCK_SIZE;
    int n = size - off < FCP_DEVMAP_BLOCK_SIZE ? size - off : FCP_DEVMAP_BLOCK_SIZE;
    if (fcp_cmd(d, FCP_OPCODE_DEVMAP_READ, &block, sizeof block, enc + off, (uint16_t)n)) {
      free(enc);
      return NULL;
    }
  }

  // base64 decode
  uint8_t *bin = malloc(size);
  size_t blen = 0;
  uint32_t acc = 0;
  int bits = 0;
  for (int i = 0; i < size; i++) {
    int v = b64val(enc[i]);
    if (v < 0) continue;
    acc = acc << 6 | v;
    bits += 6;
    if (bits >= 8) { bits -= 8; bin[blen++] = (acc >> bits) & 0xff; }
  }
  free(enc);

  // zlib inflate
  size_t cap = blen * 32 + 1;
  char *json = malloc(cap);
  z_stream s = {0};
  inflateInit(&s);
  s.next_in = bin;
  s.avail_in = (uInt)blen;
  s.next_out = (Bytef *)json;
  s.avail_out = (uInt)(cap - 1);
  int zr = inflate(&s, Z_FINISH);
  size_t jlen = cap - 1 - s.avail_out;
  inflateEnd(&s);
  free(bin);
  if (zr != Z_STREAM_END) { set_err("devmap inflate failed (%d)", zr); free(json); return NULL; }
  json[jlen] = 0;
  return json;
}
