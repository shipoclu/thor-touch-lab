// SPDX-License-Identifier: BSD-2-Clause-Patent
#import "TouchState.h"
#include <math.h>

static const CGFloat MinimumSeparation = 4.0;
static const CGFloat MinimumScale = 0.30;
static const CGFloat MaximumScale = 8.0;

@interface LabContact ()
@property(nonatomic, readwrite) NSUInteger number;
@property(nonatomic, readwrite) NSPoint position;
@end

@implementation LabContact
@end

@implementation TouchState {
    NSMutableDictionary<id<NSCopying>, LabContact *> *_contactsByIdentity;
    NSMutableArray<LabContact *> *_activeContacts;
    NSUInteger _nextNumber;
    NSUInteger _firstNumber, _secondNumber;
    TouchPose _startPose;
    NSPoint _startMidpoint;
    CGFloat _startDistance, _startAngle;
}

- (instancetype)initWithCenter:(NSPoint)center {
    self = [super init];
    if (self) {
        _contactsByIdentity = [NSMutableDictionary dictionary];
        _activeContacts = [NSMutableArray array];
        [self resetPoseAtCenter:center];
    }
    return self;
}

- (NSArray<LabContact *> *)contacts { return [_activeContacts copy]; }

- (void)updateContact:(id<NSCopying>)identity position:(NSPoint)position {
    if (!isfinite(position.x) || !isfinite(position.y)) return;
    LabContact *contact = _contactsByIdentity[identity];
    if (!contact) {
        contact = [LabContact new];
        contact.number = ++_nextNumber;
        _contactsByIdentity[identity] = contact;
        [_activeContacts addObject:contact];
    }
    contact.position = position;
}

- (void)removeContact:(id<NSCopying>)identity {
    LabContact *contact = _contactsByIdentity[identity];
    if (!contact) return;
    [_activeContacts removeObjectIdenticalTo:contact];
    [_contactsByIdentity removeObjectForKey:identity];
}

- (void)updateGesture {
    if (_activeContacts.count < 2) {
        _startDistance = 0;
        return;
    }

    // Keep the two oldest contacts as the gesture pair. Extra contacts remain visible.
    LabContact *first = _activeContacts[0];
    LabContact *second = _activeContacts[1];
    NSPoint a = first.position, b = second.position;
    CGFloat dx = b.x - a.x, dy = b.y - a.y;
    CGFloat distance = hypot(dx, dy);
    if (distance < MinimumSeparation) {
        _startDistance = 0;
        return;
    }

    NSPoint midpoint = NSMakePoint((a.x + b.x) / 2, (a.y + b.y) / 2);
    CGFloat angle = atan2(dy, dx);
    if (!_startDistance || first.number != _firstNumber || second.number != _secondNumber) {
        _firstNumber = first.number;
        _secondNumber = second.number;
        _startPose = _pose;
        _startMidpoint = midpoint;
        _startDistance = distance;
        _startAngle = angle;
        return;
    }

    CGFloat requestedScale = _startPose.scale * distance / _startDistance;
    CGFloat scale = fmin(MaximumScale, fmax(MinimumScale, requestedScale));
    CGFloat ratio = scale / _startPose.scale;
    CGFloat rotation = angle - _startAngle;
    CGFloat cosine = cos(rotation), sine = sin(rotation);
    CGFloat x = _startPose.center.x - _startMidpoint.x;
    CGFloat y = _startPose.center.y - _startMidpoint.y;
    _pose = (TouchPose){
        NSMakePoint(midpoint.x + ratio * (cosine * x - sine * y),
                    midpoint.y + ratio * (sine * x + cosine * y)),
        scale,
        remainder(_startPose.angle + rotation, 2 * M_PI),
    };
    if (scale != requestedScale) {
        // Anchor again at the limit so reversing direction immediately changes scale.
        _startPose = _pose;
        _startMidpoint = midpoint;
        _startDistance = distance;
        _startAngle = angle;
    }
}

- (void)clearContacts {
    [_activeContacts removeAllObjects];
    [_contactsByIdentity removeAllObjects];
    _startDistance = 0;
}

- (void)resetPoseAtCenter:(NSPoint)center {
    _pose = (TouchPose){center, 1, 0};
    _startDistance = 0;
    [self updateGesture];
}

- (void)moveCanvasBy:(NSSize)offset {
    _pose.center.x += offset.width;
    _pose.center.y += offset.height;
    _startDistance = 0;
}
@end
