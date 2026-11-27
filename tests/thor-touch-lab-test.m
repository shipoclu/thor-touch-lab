// SPDX-License-Identifier: BSD-2-Clause-Patent
#import "TouchState.h"
#include <assert.h>
#include <math.h>

static void CheckPose(TouchState *state, CGFloat x, CGFloat y, CGFloat scale, CGFloat angle) {
    TouchPose pose = state.pose;
    assert(fabs(pose.center.x - x) < 1e-8);
    assert(fabs(pose.center.y - y) < 1e-8);
    assert(fabs(pose.scale - scale) < 1e-8);
    assert(fabs(remainder(pose.angle - angle, 2 * M_PI)) < 1e-8);
}

int main(void) {
    @autoreleasepool {
        TouchState *state = [[TouchState alloc] initWithCenter:NSMakePoint(10, 30)];
        [state updateContact:@"first" position:NSMakePoint(0, 0)];
        [state updateGesture];
        assert(state.contacts.count == 1 && state.contacts.firstObject.number == 1);
        CheckPose(state, 10, 30, 1, 0);

        [state updateContact:@"second" position:NSMakePoint(20, 0)];
        [state updateGesture];
        [state updateContact:[NSMutableString stringWithString:@"first"] position:NSMakePoint(100, 60)];
        [state updateContact:@"second" position:NSMakePoint(100, 100)];
        [state updateGesture];
        // The initial image is 30 points above the touch midpoint. Rotate 90° and double the offset.
        CheckPose(state, 40, 80, 2, M_PI_2);
        assert(state.contacts.count == 2);
        assert(state.contacts[0].number == 1 && state.contacts[0].position.x == 100);
        assert(state.contacts[1].number == 2 && state.contacts[1].position.y == 100);

        [state updateContact:@"third" position:NSMakePoint(160, 100)];
        [state updateGesture];
        assert(state.contacts.count == 3 && state.contacts.lastObject.number == 3);
        CheckPose(state, 40, 80, 2, M_PI_2);
        [state removeContact:@"first"];
        [state updateGesture];
        CheckPose(state, 40, 80, 2, M_PI_2);
        [state updateContact:@"second" position:NSMakePoint(120, 105)];
        [state updateContact:@"third" position:NSMakePoint(180, 105)];
        [state updateGesture];
        CheckPose(state, 60, 85, 2, M_PI_2);

        [state updateContact:@"first" position:NSMakePoint(35, 25)];
        assert(state.contacts.lastObject.number == 4);
        [state removeContact:@"second"];
        [state removeContact:@"third"];
        [state removeContact:@"third"];
        [state updateGesture];
        CheckPose(state, 60, 85, 2, M_PI_2);
        [state clearContacts];
        assert(state.contacts.count == 0);
        [state resetPoseAtCenter:NSMakePoint(10, 30)];
        CheckPose(state, 10, 30, 1, 0);

        [state updateContact:@1 position:NSMakePoint(0, 0)];
        [state updateContact:@2 position:NSMakePoint(0, 0)];
        [state updateGesture];
        [state updateContact:@2 position:NSMakePoint(10, 0)];
        [state updateGesture];
        CheckPose(state, 10, 30, 1, 0);
        [state updateContact:@2 position:NSMakePoint(100, 0)];
        [state updateGesture];
        CheckPose(state, 90, 240, 8, 0);
        [state updateContact:@2 position:NSMakePoint(50, 0)];
        [state updateGesture];
        CheckPose(state, 45, 120, 4, 0);

        [state moveCanvasBy:NSMakeSize(2, -5)];
        [state updateGesture];
        CheckPose(state, 47, 115, 4, 0);
        [state resetPoseAtCenter:NSMakePoint(0, 0)];
        [state updateContact:@2 position:NSMakePoint(-50, -1)];
        [state updateGesture];
        [state updateContact:@2 position:NSMakePoint(-50, 1)];
        [state updateGesture];
        CheckPose(state, 0, 0, hypot(50, 1) / 50, atan2(1, -50));
    }
    puts("Thor Touch Lab contact and gesture tests passed");
    return 0;
}
