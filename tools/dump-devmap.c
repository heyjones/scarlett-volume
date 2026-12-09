// SPDX-License-Identifier: GPL-3.0-or-later
// Read-only: prints the Scarlett's device map JSON to stdout.
#include <stdio.h>
#include <stdlib.h>
#include "../Sources/fcp.h"
int main(void) {
  fcp_dev *d = fcp_open(0x821d);
  if (!d) { fprintf(stderr, "open: %s\n", fcp_last_error()); return 1; }
  char *j = fcp_devmap_json(d);
  if (!j) { fprintf(stderr, "devmap: %s\n", fcp_last_error()); return 1; }
  puts(j);
  fcp_close(d);
  return 0;
}
