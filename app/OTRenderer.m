// SPDX-License-Identifier: GPL-3.0-or-later
#import "OTRenderer.h"

#define CACHED 0x3000      // oltre: ripiego su CTLine (CJK, emoji)
#define BATCH 128

@implementation OTRenderer {
    CTFontRef _font[2];
    uint16_t *_glyphs[2];
    NSCache *_lines;
    CGFloat _descent;
    CGColorSpaceRef _rgb;
}

static CTFontRef loadFont(NSString *name, BOOL bold, CGFloat size)
{
    if ([name isEqualToString:@"DejaVu Sans Mono"]) {
        NSString *file = bold ? @"DejaVuSansMono-Bold" : @"DejaVuSansMono";
        NSString *path = [[NSBundle mainBundle] pathForResource:file ofType:@"ttf"];
        CGDataProviderRef p = path ? CGDataProviderCreateWithFilename([path fileSystemRepresentation]) : NULL;
        CGFontRef cg = p ? CGFontCreateWithDataProvider(p) : NULL;
        CGDataProviderRelease(p);
        if (cg) {
            CTFontRef f = CTFontCreateWithGraphicsFont(cg, size, NULL, NULL);
            CGFontRelease(cg);
            return f;
        }
    } else if ([name isEqualToString:@"Menlo"]) {
        return CTFontCreateWithName(bold ? CFSTR("Menlo-Bold") : CFSTR("Menlo-Regular"), size, NULL);
    }
    return CTFontCreateWithName(bold ? CFSTR("Courier-Bold") : CFSTR("Courier"), size, NULL);
}

- (id)initWithFont:(NSString *)name size:(CGFloat)size scale:(CGFloat)scale theme:(const OTTheme *)theme
{
    if (!(self = [super init])) return nil;
    _theme = theme;
    _rgb = CGColorSpaceCreateDeviceRGB();
    _lines = [[NSCache alloc] init];
    _lines.countLimit = 500;
    for (int i = 0; i < 2; i++) {
        _font[i] = loadFont(name, i == 1, size);
        _glyphs[i] = malloc(CACHED * sizeof(uint16_t));
        memset(_glyphs[i], 0xff, CACHED * sizeof(uint16_t));
    }
    UniChar m = 'M';
    CGGlyph g = 0;
    CGSize adv = CGSizeZero;
    CTFontGetGlyphsForCharacters(_font[0], &m, &g, 1);
    CTFontGetAdvancesForGlyphs(_font[0], kCTFontHorizontalOrientation, &g, &adv, 1);
    _cellWidth = MAX(3, floor(adv.width * scale + 0.5) / scale);
    _descent = ceil(CTFontGetDescent(_font[0]) * scale) / scale;
    _cellHeight = MAX(5, ceil((CTFontGetAscent(_font[0]) + CTFontGetDescent(_font[0])) * scale) / scale);
    return self;
}

- (void)dealloc
{
    for (int i = 0; i < 2; i++) {
        if (_font[i]) CFRelease(_font[i]);
        free(_glyphs[i]);
    }
    CGColorSpaceRelease(_rgb);
}

- (uint32_t)rgb:(uint32_t)c fallback:(uint32_t)def bold:(BOOL)bold
{
    if (!c) return def;
    if (c & OT_RGB) return c & 0xffffff;
    unsigned i = c & 255;
    if (bold && i < 8) i += 8;
    if (i < 16) return _theme->ansi[i];
    if (i < 232) {
        unsigned n = i - 16, v[3] = { n / 36, n / 6 % 6, n % 6 };
        for (int k = 0; k < 3; k++) v[k] = v[k] ? 55 + v[k] * 40 : 0;
        return v[0] << 16 | v[1] << 8 | v[2];
    }
    unsigned g = 8 + (i - 232) * 10;
    return g << 16 | g << 8 | g;
}

static void setFill(CGContextRef ctx, uint32_t c, CGFloat alpha)
{
    CGContextSetRGBFillColor(ctx, (c >> 16 & 255) / 255.0, (c >> 8 & 255) / 255.0, (c & 255) / 255.0, alpha);
}

- (void)colorsFor:(const ot_cell *)c fg:(uint32_t *)fg bg:(uint32_t *)bg
{
    BOOL rev = (c->attr & OT_REVERSE) != 0;
    uint32_t f = [self rgb:c->fg fallback:_theme->fg bold:(c->attr & OT_BOLD) != 0];
    uint32_t b = [self rgb:c->bg fallback:_theme->bg bold:NO];
    *fg = rev ? b : f;
    *bg = rev ? f : b;
    if (c->attr & OT_CONCEAL) *fg = *bg;
}

- (CGGlyph)glyph:(uint32_t)ch font:(int)b
{
    if (ch >= CACHED) return 0;
    if (_glyphs[b][ch] == 0xffff) {
        UniChar u = (UniChar)ch;
        CGGlyph g = 0;
        if (!CTFontGetGlyphsForCharacters(_font[b], &u, &g, 1)) g = 0;
        _glyphs[b][ch] = g;
    }
    return _glyphs[b][ch];
}

// carattere che il font non ha (o con segno combinante): CTLine con i font di sistema, stretto nella cella
- (void)drawFallback:(const ot_cell *)c bold:(int)b x:(CGFloat)x context:(CGContextRef)ctx
{
    char utf8[9];
    size_t n = ot_utf8_encode(c->ch, utf8);
    if (c->comb) n += ot_utf8_encode(c->comb, utf8 + n);
    NSString *s = [[NSString alloc] initWithBytes:utf8 length:n encoding:NSUTF8StringEncoding];
    if (!s) return;
    NSString *key = b ? [@"b" stringByAppendingString:s] : [@"r" stringByAppendingString:s];
    id line = [_lines objectForKey:key];
    if (!line) {
        NSDictionary *attr = @{ (__bridge id)kCTFontAttributeName : (__bridge id)_font[b],
                                (__bridge id)kCTForegroundColorFromContextAttributeName : @YES };
        NSAttributedString *a = [[NSAttributedString alloc] initWithString:s attributes:attr];
        line = CFBridgingRelease(CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)a));
        if (!line) return;
        [_lines setObject:line forKey:key];
    }
    CGFloat room = _cellWidth * (c->width == 2 ? 2 : 1);
    double w = CTLineGetTypographicBounds((__bridge CTLineRef)line, NULL, NULL, NULL);
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, CGRectMake(x, 0, room, _cellHeight));
    CGContextTranslateCTM(ctx, x, _descent);
    if (w > room) CGContextScaleCTM(ctx, room / w, 1);
    CGContextSetTextPosition(ctx, 0, 0);
    CTLineDraw((__bridge CTLineRef)line, ctx);
    CGContextRestoreGState(ctx);
}

- (void)drawCells:(const ot_cell *)cells cols:(int)cols context:(CGContextRef)ctx width:(CGFloat)width
           cursor:(int)cursor style:(int)style selFrom:(int)selFrom selTo:(int)selTo
{
    CGFloat cw = _cellWidth, ch = _cellHeight;
    CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
    setFill(ctx, _theme->bg, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, width, ch));
    // sfondi, a tratti dello stesso colore
    uint32_t fg, bg, run = _theme->bg;
    int start = 0;
    for (int i = 0; i <= cols; i++) {
        bg = _theme->bg;
        if (i < cols) [self colorsFor:&cells[i] fg:&fg bg:&bg];
        if (bg != run) {
            if (run != _theme->bg) {
                setFill(ctx, run, 1);
                CGContextFillRect(ctx, CGRectMake(start * cw, 0, (i - start) * cw, ch));
            }
            run = bg;
            start = i;
        }
    }
    if (selFrom >= 0 && selTo >= selFrom) {
        setFill(ctx, 0x3a7bd5, 0.55);
        CGContextFillRect(ctx, CGRectMake(selFrom * cw, 0, (MIN(selTo, cols - 1) - selFrom + 1) * cw, ch));
    }
    BOOL block = cursor >= 0 && cursor < cols && style == 0;
    if (block) {
        setFill(ctx, _theme->cursor, 1);
        CGContextFillRect(ctx, CGRectMake(cursor * cw, 0, cw * (cells[cursor].width == 2 ? 2 : 1), ch));
    }
    CGGlyph glyphs[BATCH];
    CGPoint pos[BATCH];
    int n = 0, bold = 0;
    uint32_t color = 0;
    for (int i = 0; i < cols; i++) {
        const ot_cell *c = &cells[i];
        if (!c->width) continue;
        [self colorsFor:c fg:&fg bg:&bg];
        if (block && i == cursor) fg = _theme->bg;
        if (c->attr & (OT_UNDERLINE | OT_STRIKE)) {
            setFill(ctx, fg, 1);
            CGFloat w = cw * c->width;
            if (c->attr & OT_UNDERLINE) CGContextFillRect(ctx, CGRectMake(i * cw, MAX(0, _descent - 2), w, 1));
            if (c->attr & OT_STRIKE) CGContextFillRect(ctx, CGRectMake(i * cw, ch / 2, w, 1));
        }
        if (!c->ch || c->ch == ' ') continue;
        int b = (c->attr & OT_BOLD) ? 1 : 0;
        CGGlyph g = c->comb ? 0 : [self glyph:c->ch font:b];
        if (n && (!g || b != bold || fg != color || n == BATCH)) {
            setFill(ctx, color, 1);
            CTFontDrawGlyphs(_font[bold], glyphs, pos, n, ctx);
            n = 0;
        }
        if (!g) {
            setFill(ctx, fg, 1);
            [self drawFallback:c bold:b x:i * cw context:ctx];
            continue;
        }
        bold = b;
        color = fg;
        glyphs[n] = g;
        pos[n++] = CGPointMake(i * cw, _descent);
    }
    if (n) {
        setFill(ctx, color, 1);
        CTFontDrawGlyphs(_font[bold], glyphs, pos, n, ctx);
    }
    if (cursor >= 0 && cursor < cols && style) {
        setFill(ctx, _theme->cursor, 1);
        CGContextFillRect(ctx, style == 1 ? CGRectMake(cursor * cw, 0, cw, 2) : CGRectMake(cursor * cw, 0, 2, ch));
    }
}
@end
