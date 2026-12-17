#include "fcp.h"
#include <stdlib.h>
#include <string.h>
#include <CoreGraphics/CoreGraphics.h>

// CGContextDrawConicGradient isn't exposed to Swift, so wrap it.
static inline void SVDrawConicGradient(CGContextRef c, CGGradientRef g, CGPoint center, CGFloat angle) {
    CGContextDrawConicGradient(c, g, center, angle);
}
