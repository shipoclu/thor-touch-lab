// SPDX-License-Identifier: BSD-2-Clause-Patent
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum {
    ThorTouchVendor = 0x1209,
    ThorTouchUpper = 0x5805,
    ThorTouchLower = 0x5806,
    ThorTouchHeadCount = 2,
    ThorTouchMaxSlots = 10,
    ThorTouchAxisMax = 32767,
};

typedef struct {
    uint16_t x, y;
    bool active;
} TouchReportSlot;

typedef struct {
    size_t slotCount;
    TouchReportSlot slots[ThorTouchMaxSlots];
} TouchReport;

bool DecodeTouchReport(unsigned product, const uint8_t *bytes, size_t length, TouchReport *report);
