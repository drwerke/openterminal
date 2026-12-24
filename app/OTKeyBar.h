// SPDX-License-Identifier: GPL-3.0-or-later
// Barra dei tasti che la tastiera di iOS non ha.
#import "OTCommon.h"
#include "ot_term.h"

@class OTKeyBar;
@protocol OTKeyBarDelegate <NSObject>
- (void)keyBar:(OTKeyBar *)bar key:(ot_key)key;
- (void)keyBar:(OTKeyBar *)bar text:(NSString *)s;
- (void)keyBarPaste:(OTKeyBar *)bar;
- (void)keyBarHide:(OTKeyBar *)bar;
@end

@interface OTKeyBar : UIView
@property (nonatomic, weak) id<OTKeyBarDelegate> delegate;
@property (nonatomic, readonly) int modifiers;
- (void)consumeModifiers;   // toglie Ctrl e Alt non bloccati
@end
