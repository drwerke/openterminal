// SPDX-License-Identifier: GPL-3.0-or-later
// Disegno di una riga con CoreText/CoreGraphics. Non usa UIApplication: vale anche per la diagnostica.
#import <CoreText/CoreText.h>
#import "OTSettings.h"
#include "ot_term.h"

@interface OTRenderer : NSObject
@property (nonatomic, readonly) CGFloat cellWidth, cellHeight;
@property (nonatomic, readonly) const OTTheme *theme;
- (id)initWithFont:(NSString *)name size:(CGFloat)size scale:(CGFloat)scale theme:(const OTTheme *)theme;
// ctx con l'asse y verso l'alto e l'origine in basso a sinistra della riga
- (void)drawCells:(const ot_cell *)cells cols:(int)cols context:(CGContextRef)ctx width:(CGFloat)width
           cursor:(int)cursor style:(int)style selFrom:(int)selFrom selTo:(int)selTo;
@end
