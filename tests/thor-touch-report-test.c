// SPDX-License-Identifier: BSD-2-Clause-Patent
#include "TouchReport.h"
#include <assert.h>
#include <stdio.h>

static void CheckReport(unsigned product, size_t count) {
    uint8_t bytes[62] = {1};
    size_t last = 1 + (count - 1) * 6;
    size_t length = 2 + count * 6;
    for (size_t slot = 0; slot < count; ++slot) {
        bytes[1 + slot * 6] = 4;
        bytes[2 + slot * 6] = (uint8_t)(slot + 1);
    }
    bytes[1] = 7;
    bytes[3] = 0x39;
    bytes[4] = 0x30;
    bytes[last] = 7;
    bytes[last + 4] = 0xff;
    bytes[last + 5] = 0x7f;
    bytes[length - 1] = 2;

    TouchReport frame;
    assert(DecodeTouchReport(product, bytes, length, &frame));
    assert(frame.slotCount == count);
    assert(frame.slots[0].active && frame.slots[0].x == 12345 && frame.slots[0].y == 0);
    assert(!frame.slots[1].active);
    assert(frame.slots[count - 1].active && frame.slots[count - 1].y == ThorTouchAxisMax);

    assert(!DecodeTouchReport(product, bytes, length - 1, &frame));
    assert(!DecodeTouchReport(0x5804, bytes, length, &frame));
    bytes[0] = 2;
    assert(!DecodeTouchReport(product, bytes, length, &frame));
    bytes[0] = 1;
    bytes[last + 1] = 1;
    assert(!DecodeTouchReport(product, bytes, length, &frame));
    bytes[last + 1] = (uint8_t)count;
    bytes[last + 5] = 0x80;
    assert(!DecodeTouchReport(product, bytes, length, &frame));
    bytes[last + 5] = 0x7f;
    bytes[1] = 0x87;
    assert(!DecodeTouchReport(product, bytes, length, &frame));
    bytes[1] = 4;
    assert(!DecodeTouchReport(product, bytes, length, &frame));
    assert(frame.slots[0].active);
    bytes[length - 1] = 1;
    assert(DecodeTouchReport(product, bytes, length, &frame));
    assert(!frame.slots[0].active && frame.slots[count - 1].active);
    bytes[last] = 4;
    bytes[length - 1] = 0;
    assert(DecodeTouchReport(product, bytes, length, &frame));
    assert(!frame.slots[count - 1].active);
}

int main(void) {
    CheckReport(ThorTouchUpper, 10);
    CheckReport(ThorTouchLower, 5);
    puts("Thor Touch Lab HID report tests passed");
    return 0;
}
