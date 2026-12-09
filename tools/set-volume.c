// SPDX-License-Identifier: GPL-3.0-or-later
// Sets master volume (dB, -127..0) and prints read-back.
#include <stdio.h>
#include <stdlib.h>
#include "../Sources/fcp.h"
int main(int argc, char **argv) {
  if (argc != 2) { fprintf(stderr, "usage: set-volume <dB -127..0>\n"); return 2; }
  int v = atoi(argv[1]);
  if (v < -127 || v > 0) { fprintf(stderr, "out of range\n"); return 2; }
  fcp_dev *d = fcp_open(0x821d);
  if (!d) { fprintf(stderr, "open: %s\n", fcp_last_error()); return 1; }
  int32_t before, after;
  fcp_data_read(d, 1808, 2, 1, &before);
  if (fcp_data_write(d, 1808, 2, v) || fcp_data_notify(d, 1)) { fprintf(stderr, "write: %s\n", fcp_last_error()); return 1; }
  fcp_data_read(d, 1808, 2, 1, &after);
  printf("before=%d after=%d\n", before, after);
  fcp_close(d);
  return 0;
}
