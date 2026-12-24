// SPDX-License-Identifier: GPL-3.0-or-later
// Una scheda: motore, shell e ritmo di aggiornamento sul thread principale.
#import "OTCommon.h"
#include "ot_term.h"

@class OTSession;
@protocol OTSessionDelegate <NSObject>
- (void)sessionDidUpdate:(OTSession *)s;
- (void)sessionTitleChanged:(OTSession *)s;
- (void)sessionBell:(OTSession *)s;
@end

@interface OTSession : NSObject
@property (nonatomic, weak) id<OTSessionDelegate> delegate;
@property (nonatomic, readonly) ot_term *term;
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly) BOOL finished;
- (id)initWithRows:(int)rows cols:(int)cols number:(int)number;
- (void)resizeRows:(int)rows cols:(int)cols;
- (void)close;   // obbligatoria prima di rilasciare l'oggetto
@end
