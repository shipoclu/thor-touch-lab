// SPDX-License-Identifier: BSD-2-Clause-Patent
#import <Foundation/Foundation.h>

typedef struct {
    NSPoint center;
    CGFloat scale;
    CGFloat angle;
} TouchPose;

@interface LabContact : NSObject
@property(nonatomic, readonly) NSUInteger number;
@property(nonatomic, readonly) NSPoint position;
@end

@interface TouchState : NSObject
@property(nonatomic, readonly) TouchPose pose;
@property(nonatomic, readonly) NSArray<LabContact *> *contacts;
- (instancetype)initWithCenter:(NSPoint)center;
- (void)updateContact:(id<NSCopying>)identity position:(NSPoint)position;
- (void)removeContact:(id<NSCopying>)identity;
- (void)updateGesture;
- (void)clearContacts;
- (void)resetPoseAtCenter:(NSPoint)center;
- (void)moveCanvasBy:(NSSize)offset;
@end
