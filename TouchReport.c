// SPDX-License-Identifier: BSD-2-Clause-Patent
#include "TouchReport.h"

bool DecodeTouchReport(unsigned product, const uint8_t *bytes, size_t length, TouchReport *report) {
    size_t slots = product == ThorTouchUpper ? 10 : product == ThorTouchLower ? 5 : 0;
    const size_t stride = 6;
    if (!slots || length != 2 + slots * stride || bytes[0] != 1) return false;

    TouchReport frame = {.slotCount = slots};
    size_t contacts = 0;
    for (size_t i = 0; i < slots; ++i) {
        const uint8_t *finger = bytes + 1 + i * stride;
        uint16_t x = finger[2] | (finger[3] << 8);
        uint16_t y = finger[4] | (finger[5] << 8);
        if ((finger[0] & ~7) || finger[1] != i + 1 || x > ThorTouchAxisMax || y > ThorTouchAxisMax)
            return false;
        bool active = finger[0] & 1;
        frame.slots[i] = (TouchReportSlot){x, y, active};
        if (active) ++contacts;
    }
    if (bytes[length - 1] != contacts) return false;
    *report = frame;
    return true;
}
