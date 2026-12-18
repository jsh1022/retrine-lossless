#pragma once

// Keep CSS at its authored size (some styles use absolute pixels), but sample
// it more densely and hand iOS the same 3:4 raster as the Metal movie path.
enum {
    SGPortLockCardWidth = 480,
    SGPortLockCardHeight = 640,
    SGPortLockVideoWidth = 960,
    SGPortLockVideoHeight = 1280,
    SGPortLockVideoFPS = 15,
    // Keep roughly the same bits per pixel as 480x640 at 2 Mb/s.
    SGPortLockMovieBitRate = 8000000,
};

_Static_assert(SGPortLockCardWidth * 4 == SGPortLockCardHeight * 3, "lock card requires 3:4 aspect");
_Static_assert(SGPortLockVideoWidth * 4 == SGPortLockVideoHeight * 3, "lock video requires 3:4 aspect");
_Static_assert(SGPortLockVideoWidth % 2 == 0 && SGPortLockVideoHeight % 2 == 0, "H.264 requires even dimensions");
