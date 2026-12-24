// SPDX-License-Identifier: GPL-3.0-or-later
// Una vista per riga visibile, riusata per identità della riga: l'output che scorre sposta i livelli e
// ridisegna solo le righe nuove o cambiate.
#import "OTTerminalView.h"
#import <QuartzCore/QuartzCore.h>

#define PAD 1

@interface OTRowView : UIView
@property (nonatomic, strong) OTRenderer *renderer;
- (void)setCells:(const ot_cell *)cells cols:(int)cols cursor:(int)cursor style:(int)style from:(int)from to:(int)to
        renderer:(OTRenderer *)r;
@end

@implementation OTRowView {
    NSMutableData *_cells;
    int _cols, _cursor, _style, _from, _to;
}
- (void)setCells:(const ot_cell *)cells cols:(int)cols cursor:(int)cursor style:(int)style from:(int)from to:(int)to
        renderer:(OTRenderer *)r
{
    size_t size = (size_t)cols * sizeof *cells;
    if (r == _renderer && cols == _cols && cursor == _cursor && style == _style && from == _from && to == _to &&
        !memcmp([_cells bytes], cells, size))
        return;
    _renderer = r;
    _cols = cols;
    _cursor = cursor;
    _style = style;
    _from = from;
    _to = to;
    _cells = [NSMutableData dataWithBytes:cells length:size];
    self.accessibilityLabel = nil;
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect
{
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextTranslateCTM(ctx, 0, self.bounds.size.height);
    CGContextScaleCTM(ctx, 1, -1);
    CGContextTranslateCTM(ctx, PAD, 0);
    [_renderer drawCells:[_cells bytes] cols:_cols context:ctx width:self.bounds.size.width
                  cursor:_cursor style:_style selFrom:_from selTo:_to];
}
// accessibilità: il testo della riga, costruito solo quando VoiceOver lo chiede
- (BOOL)isAccessibilityElement { return YES; }
- (NSString *)accessibilityLabel
{
    const ot_cell *c = [_cells bytes];
    NSMutableString *s = [NSMutableString string];
    for (int i = 0; i < _cols; i++) {
        if (!c[i].width) continue;
        char u[4];
        size_t n = ot_utf8_encode(c[i].ch ? c[i].ch : ' ', u);
        NSString *ch = [[NSString alloc] initWithBytes:u length:n encoding:NSUTF8StringEncoding];
        if (ch) [s appendString:ch];
    }
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}
@end

typedef struct { uint64_t line; int col; } OTPoint;   // riga con identità stabile

@implementation OTTerminalView {
    NSMutableArray *_rows;
    BOOL _follow, _selecting, _refreshing;
    OTPoint _anchor, _head;
    uint64_t _dropped;
    int _pinchSize;
}

- (id)initWithFrame:(CGRect)frame
{
    if (!(self = [super initWithFrame:frame])) return nil;
    _rows = [NSMutableArray array];
    _follow = YES;
    self.delegate = self;
    self.scrollsToTop = NO;
    self.alwaysBounceVertical = YES;
    self.opaque = YES;
    _autocorrectionType = UITextAutocorrectionTypeNo;
    _autocapitalizationType = UITextAutocapitalizationTypeNone;
    _spellCheckingType = UITextSpellCheckingTypeNo;
    _keyboardType = UIKeyboardTypeDefault;
    _keyboardAppearance = UIKeyboardAppearanceDefault;
    _returnKeyType = UIReturnKeyDefault;
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]];
    [self addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(press:)]];
    [self addGestureRecognizer:[[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(pinch:)]];
    return self;
}

- (void)setSession:(OTSession *)session
{
    _session = session;
    _follow = YES;
    _selecting = NO;
    _dropped = session ? ot_term_dropped(session.term) : 0;
    [self refresh];
}

- (void)setRenderer:(OTRenderer *)renderer
{
    _renderer = renderer;
    uint32_t bg = renderer.theme->bg;
    self.backgroundColor = [UIColor colorWithRed:(bg >> 16 & 255) / 255.0 green:(bg >> 8 & 255) / 255.0
                                            blue:(bg & 255) / 255.0 alpha:1];
    for (UIView *v in _rows) [v removeFromSuperview];
    [_rows removeAllObjects];
    [self refresh];
}

- (void)getRows:(int *)rows cols:(int *)cols
{
    *cols = MAX(2, (int)((self.bounds.size.width - 2 * PAD) / _renderer.cellWidth));
    *rows = MAX(1, (int)(self.bounds.size.height / _renderer.cellHeight));
}

- (void)scrollToBottom
{
    _follow = YES;
    [self refresh];
}

- (void)scrollViewDidScroll:(UIScrollView *)s
{
    if (!_refreshing && (self.tracking || self.decelerating))
        _follow = self.contentOffset.y >= self.contentSize.height - self.bounds.size.height - _renderer.cellHeight / 2;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    if (!_refreshing) [self refresh];
}

static int order(OTPoint a, OTPoint b)
{
    if (a.line != b.line) return a.line < b.line ? -1 : 1;
    return a.col - b.col;
}

- (void)refresh
{
    if (!_session || !_renderer || _refreshing) return;
    _refreshing = YES;
    ot_term *t = _session.term;
    CGFloat ch = _renderer.cellHeight, width = self.bounds.size.width, height = self.bounds.size.height;
    int hist = ot_term_history(t), rows = ot_term_rows(t), cols = ot_term_cols(t), total = hist + rows;
    uint64_t dropped = ot_term_dropped(t);
    CGSize size = CGSizeMake(width, MAX(height, total * ch));
    if (!CGSizeEqualToSize(size, self.contentSize)) self.contentSize = size;
    CGFloat y = self.contentOffset.y, max = size.height - height;
    if (_follow && !self.tracking) y = max;
    else if (dropped > _dropped) y = MAX(0, y - (CGFloat)(dropped - _dropped) * ch);
    _dropped = dropped;
    if (y != self.contentOffset.y && (_follow || y >= 0)) self.contentOffset = CGPointMake(0, y);
    y = self.contentOffset.y;

    NSUInteger slots = MIN(256, (NSUInteger)(height / ch) + 3);
    while ([_rows count] < slots) {
        OTRowView *v = [[OTRowView alloc] initWithFrame:CGRectZero];
        v.opaque = YES;
        v.userInteractionEnabled = NO;
        v.contentMode = UIViewContentModeRedraw;
        [self addSubview:v];
        [_rows addObject:v];
    }
    slots = [_rows count];
    int first = MAX(0, (int)floor(y / ch)), last = MIN(total - 1, (int)floor((y + height) / ch));
    int crow, ccol, cvis;
    ot_term_cursor(t, &crow, &ccol, &cvis);
    int style = (int)[OTSettings integer:@"cursor"];
    OTPoint a = _anchor, b = _head;
    if (order(a, b) > 0) { a = _head; b = _anchor; }
    NSMutableData *buf = [NSMutableData dataWithLength:(NSUInteger)cols * sizeof(ot_cell)];
    ot_cell *cells = [buf mutableBytes];
    BOOL used[256] = { NO };
    for (int line = first; line <= last; line++) {
        uint64_t ident = dropped + (uint64_t)line;
        NSUInteger slot = (NSUInteger)(ident % slots);
        used[slot] = YES;
        OTRowView *v = _rows[slot];
        v.hidden = NO;
        CGRect f = CGRectMake(0, line * ch, width, ch);
        if (!CGRectEqualToRect(v.frame, f)) v.frame = f;
        ot_term_get_line(t, line, cells, cols);
        int from = -1, to = -1;
        if (_selecting && ident >= a.line && ident <= b.line) {
            from = ident == a.line ? a.col : 0;
            to = ident == b.line ? b.col : cols - 1;
        }
        [v setCells:cells cols:cols cursor:(cvis && !_session.finished && line == hist + crow) ? ccol : -1
              style:style from:from to:to renderer:_renderer];
    }
    for (NSUInteger i = 0; i < slots; i++) {
        if (i >= 256 || !used[i]) [_rows[i] setHidden:YES];
    }
    _refreshing = NO;
}

// ---- tocchi ----

- (OTPoint)pointAt:(CGPoint)p
{
    ot_term *t = _session.term;
    int total = ot_term_history(t) + ot_term_rows(t);
    int line = MIN(total - 1, MAX(0, (int)(p.y / _renderer.cellHeight)));
    int col = MIN(ot_term_cols(t) - 1, MAX(0, (int)((p.x - PAD) / _renderer.cellWidth)));
    return (OTPoint){ ot_term_dropped(t) + (uint64_t)line, col };
}

- (void)tap:(UITapGestureRecognizer *)g
{
    if (_session.finished) { [_terminalDelegate terminalViewClose:self]; return; }
    if (_selecting) {
        _selecting = NO;
        [[UIMenuController sharedMenuController] setMenuVisible:NO animated:YES];
        [self refresh];
        return;
    }
    if ([self isFirstResponder] && ot_term_mouse_mode(_session.term)) {
        OTPoint p = [self pointAt:[g locationInView:self]];
        int row = (int)(p.line - ot_term_dropped(_session.term)) - ot_term_history(_session.term);
        if (row >= 0) ot_term_click(_session.term, row, p.col);
    }
    [self becomeFirstResponder];
}

- (void)press:(UILongPressGestureRecognizer *)g
{
    if (!_session) return;
    CGPoint p = [g locationInView:self];
    OTPoint at = [self pointAt:p];
    if (g.state == UIGestureRecognizerStateBegan) {
        // parola sotto il dito
        int cols = ot_term_cols(_session.term);
        NSMutableData *d = [NSMutableData dataWithLength:(NSUInteger)cols * sizeof(ot_cell)];
        ot_cell *c = [d mutableBytes];
        ot_term_get_line(_session.term, (int)(at.line - ot_term_dropped(_session.term)), c, cols);
        _anchor = _head = at;
        #define WORD(i) (!c[i].width || (c[i].ch && c[i].ch != ' '))
        if (WORD(at.col)) {
            while (_anchor.col > 0 && WORD(_anchor.col - 1)) _anchor.col--;
            while (_head.col < cols - 1 && WORD(_head.col + 1)) _head.col++;
        }
        #undef WORD
        _selecting = YES;
        self.scrollEnabled = NO;
    } else if (g.state == UIGestureRecognizerStateChanged) {
        _head = at;
        // ai bordi la vista scorre
        CGFloat dy = p.y - self.contentOffset.y, ch = _renderer.cellHeight;
        CGFloat max = self.contentSize.height - self.bounds.size.height;
        if (dy < ch * 2) self.contentOffset = CGPointMake(0, MAX(0, self.contentOffset.y - ch));
        else if (dy > self.bounds.size.height - ch * 2) self.contentOffset = CGPointMake(0, MIN(max, self.contentOffset.y + ch));
        _follow = NO;
    } else {
        self.scrollEnabled = YES;
        [self showMenuAt:p];
    }
    [self refresh];
}

- (void)showMenuAt:(CGPoint)p
{
    [self becomeFirstResponder];
    UIMenuController *m = [UIMenuController sharedMenuController];
    [m setTargetRect:CGRectMake(p.x - 1, p.y - _renderer.cellHeight, 2, _renderer.cellHeight) inView:self];
    [m setMenuVisible:YES animated:YES];
}

- (void)pinch:(UIPinchGestureRecognizer *)g
{
    if (g.state == UIGestureRecognizerStateBegan) _pinchSize = (int)[OTSettings integer:@"fontSize"];
    else if (g.state == UIGestureRecognizerStateEnded)
        [_terminalDelegate terminalView:self zoomTo:MIN(24, MAX(6, (int)lround(_pinchSize * g.scale)))];
}

- (BOOL)canBecomeFirstResponder { return YES; }

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender
{
    if (action == @selector(copy:)) return _selecting;
    if (action == @selector(paste:)) return !_session.finished && [[UIPasteboard generalPasteboard] containsPasteboardTypes:UIPasteboardTypeListString];
    if (action == @selector(selectAll:)) return _session != nil;
    return NO;
}

- (void)copy:(id)sender
{
    if (!_selecting) return;
    ot_term *t = _session.term;
    uint64_t d = ot_term_dropped(t);
    int l0 = _anchor.line > d ? (int)(_anchor.line - d) : 0, l1 = _head.line > d ? (int)(_head.line - d) : 0;
    char *s = ot_term_copy(t, l0, _anchor.col, l1, _head.col);
    if (s) [UIPasteboard generalPasteboard].string = [NSString stringWithUTF8String:s] ?: @"";
    free(s);
    _selecting = NO;
    [self refresh];
}

- (void)paste:(id)sender { [_terminalDelegate terminalViewPaste:self]; }

- (void)selectAll:(id)sender
{
    ot_term *t = _session.term;
    _selecting = YES;
    _anchor = (OTPoint){ ot_term_dropped(t), 0 };
    _head = (OTPoint){ ot_term_dropped(t) + (uint64_t)(ot_term_history(t) + ot_term_rows(t) - 1), ot_term_cols(t) - 1 };
    [self refresh];
    CGPoint at = CGPointMake(self.bounds.size.width / 2, self.contentOffset.y + self.bounds.size.height / 2);
    dispatch_async(dispatch_get_main_queue(), ^{ [self showMenuAt:at]; });
}

- (void)pasteString:(NSString *)s
{
    if (!_session || _session.finished || ![s length]) return;
    NSData *d = [s dataUsingEncoding:NSUTF8StringEncoding];
    ot_term_paste(_session.term, [d bytes], [d length]);
    [self scrollToBottom];
}

// ---- tastiera ----

- (UIView *)inputAccessoryView { return _keyBar; }
- (BOOL)hasText { return YES; }   // così Canc si ripete

- (void)afterInput
{
    [_keyBar consumeModifiers];
    if (_selecting) _selecting = NO;
    [self scrollToBottom];
}

- (void)insertText:(NSString *)text
{
    if (!_session) return;
    if (_session.finished) {
        if ([text isEqualToString:@"\n"]) [_terminalDelegate terminalViewClose:self];
        return;
    }
    int mods = _keyBar.modifiers;
    NSData *d = [text dataUsingEncoding:NSUTF8StringEncoding];
    const char *p = [d bytes];
    for (size_t i = 0, len = [d length]; i < len; ) {
        uint32_t cp;
        i += ot_utf8_decode(p + i, len - i, &cp);
        ot_term_text(_session.term, cp, mods);
    }
    [self afterInput];
}

- (void)deleteBackward
{
    if (!_session || _session.finished) return;
    ot_term_key(_session.term, OT_KEY_BACKSPACE, _keyBar.modifiers);
    [self afterInput];
}

- (void)keyBar:(OTKeyBar *)bar key:(ot_key)key
{
    if (!_session || _session.finished) return;
    ot_term_key(_session.term, key, bar.modifiers);
    [self afterInput];
}

- (void)keyBar:(OTKeyBar *)bar text:(NSString *)s { [self insertText:s]; }
- (void)keyBarPaste:(OTKeyBar *)bar { if (_session && !_session.finished) [_terminalDelegate terminalViewPaste:self]; }
- (void)keyBarHide:(OTKeyBar *)bar { [self resignFirstResponder]; }
@end
