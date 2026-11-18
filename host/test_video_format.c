#include "../vitis/iic_test/src/video_format.h"

#if defined(VIDEO_FORMAT_UYVY)
_Static_assert(VIDEO_FRAME_BYTES == 16588800u, "UYVY frame bytes");
_Static_assert(VIDEO_HSIZE == 7680u, "UYVY line bytes");
_Static_assert(VIDEO_LINE_BEATS == 480u, "UYVY line beats");
#else
_Static_assert(VIDEO_FRAME_BYTES == 12441600u, "RAW12 frame bytes");
_Static_assert(VIDEO_HSIZE == 5760u, "RAW12 line bytes");
_Static_assert(VIDEO_LINE_BEATS == 360u, "RAW12 line beats");
#endif

int main(void) {
    return VIDEO_VSIZE == 2160u && VIDEO_SLOTS == 3u ? 0 : 1;
}
