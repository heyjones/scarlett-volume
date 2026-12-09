// SPDX-License-Identifier: GPL-3.0-or-later
// Read-only: prints master volume, mute and dim.
#include <stdio.h>
#include "../Sources/fcp.h"
int main(void) {
  fcp_dev *d = fcp_open(0x821d);
  if (!d) { fprintf(stderr, "open: %s\n", fcp_last_error()); return 1; }
  int32_t vol, mute, dim;
  if (fcp_data_read(d, 1808, 2, 1, &vol) || fcp_data_read(d, 58, 1, 0, &mute) ||
      fcp_data_read(d, 59, 1, 0, &dim)) { fprintf(stderr, "read: %s\n", fcp_last_error()); return 1; }
  printf("masterVolume=%d dB mute=%d dim=%d\n", vol, mute, dim);
  fcp_close(d);
  return 0;
}
