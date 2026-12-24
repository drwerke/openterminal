// SPDX-License-Identifier: GPL-3.0-or-later
#import "OTKeyBar.h"
#import <QuartzCore/QuartzCore.h>

@interface OTKeyScroll : UIScrollView
@end
@implementation OTKeyScroll
- (BOOL)touchesShouldCancelInContentView:(UIView *)view { return YES; }   // si scorre anche partendo da un tasto
@end

enum { STICKY_OFF, STICKY_ONCE, STICKY_LOCKED };

@implementation OTKeyBar {
    UIScrollView *_scroll;
    UIButton *_hide, *_ctrl, *_alt;
    NSArray *_keys;
    int _ctrlState, _altState, _repeated;
    CFAbsoluteTime _ctrlAt, _altAt;
    NSTimer *_timer;
}

- (UIButton *)button:(NSString *)title label:(NSString *)label
{
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateHighlighted];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.backgroundColor = [UIColor colorWithWhite:0.92 alpha:1];
    b.layer.cornerRadius = 4;
    b.accessibilityLabel = label ?: title;
    return b;
}

- (id)initWithFrame:(CGRect)frame
{
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithRed:0.60 green:0.63 blue:0.68 alpha:1];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _scroll = [[OTKeyScroll alloc] initWithFrame:CGRectZero];
    _scroll.showsHorizontalScrollIndicator = NO;
    _scroll.scrollsToTop = NO;
    [self addSubview:_scroll];
    // titolo, etichetta per VoiceOver, tasto (0 = testo, -1 Ctrl, -2 Alt, -3 incolla)
    _keys = @[
        @[ @"Esc", @"Escape", @(OT_KEY_ESC) ], @[ @"Tab", @"Tab", @(OT_KEY_TAB) ], @[ @"Ctrl", @"Control", @-1 ],
        @[ @"Alt", @"Alt", @-2 ], @[ @"←", L(@"Left arrow"), @(OT_KEY_LEFT) ], @[ @"↓", L(@"Down arrow"), @(OT_KEY_DOWN) ],
        @[ @"↑", L(@"Up arrow"), @(OT_KEY_UP) ], @[ @"→", L(@"Right arrow"), @(OT_KEY_RIGHT) ], @[ @"|", @"|", @0 ],
        @[ @"/", @"/", @0 ], @[ @"-", @"-", @0 ], @[ @"~", @"~", @0 ], @[ @"Home", @"Home", @(OT_KEY_HOME) ],
        @[ @"End", @"End", @(OT_KEY_END) ], @[ @"PgUp", L(@"Page up"), @(OT_KEY_PGUP) ],
        @[ @"PgDn", L(@"Page down"), @(OT_KEY_PGDN) ], @[ L(@"Paste"), L(@"Paste"), @-3 ],
        @[ @"Ins", L(@"Insert"), @(OT_KEY_INS) ], @[ @"Del", L(@"Forward delete"), @(OT_KEY_DEL) ],
        @[ @"F1", @"F1", @(OT_KEY_F1) ], @[ @"F2", @"F2", @(OT_KEY_F1 + 1) ], @[ @"F3", @"F3", @(OT_KEY_F1 + 2) ],
        @[ @"F4", @"F4", @(OT_KEY_F1 + 3) ], @[ @"F5", @"F5", @(OT_KEY_F1 + 4) ], @[ @"F6", @"F6", @(OT_KEY_F1 + 5) ],
        @[ @"F7", @"F7", @(OT_KEY_F1 + 6) ], @[ @"F8", @"F8", @(OT_KEY_F1 + 7) ], @[ @"F9", @"F9", @(OT_KEY_F1 + 8) ],
        @[ @"F10", @"F10", @(OT_KEY_F1 + 9) ], @[ @"F11", @"F11", @(OT_KEY_F1 + 10) ], @[ @"F12", @"F12", @(OT_KEY_F12) ]
    ];
    NSInteger i = 0;
    for (NSArray *k in _keys) {
        UIButton *b = [self button:k[0] label:k[1]];
        b.tag = i++;
        [b addTarget:self action:@selector(down:) forControlEvents:UIControlEventTouchDown];
        [b addTarget:self action:@selector(up:) forControlEvents:UIControlEventTouchUpInside];
        [b addTarget:self action:@selector(stop) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
        [_scroll addSubview:b];
        if ([k[2] intValue] == -1) _ctrl = b;
        if ([k[2] intValue] == -2) _alt = b;
    }
    _hide = [self button:@"▾" label:L(@"Hide keyboard")];
    [_hide addTarget:self action:@selector(hide) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_hide];
    return self;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, x = 3;
    _hide.frame = CGRectMake(w - 35, 3, 32, h - 6);
    _scroll.frame = CGRectMake(0, 0, w - 38, h);
    for (NSUInteger i = 0; i < [_keys count]; i++) {
        NSString *t = _keys[i][0];
        CGFloat text = [t sizeWithFont:[UIFont boldSystemFontOfSize:14]].width;
        CGFloat bw = MAX(OT_ISPAD ? 52 : 33, ceil(text) + 12);
        for (UIView *v in _scroll.subviews)
            if ([v isKindOfClass:[UIButton class]] && v.tag == (NSInteger)i) v.frame = CGRectMake(x, 3, bw, h - 6);
        x += bw + 3;
    }
    _scroll.contentSize = CGSizeMake(x, h);
}

- (int)modifiers { return (_ctrlState ? OT_MOD_CTRL : 0) | (_altState ? OT_MOD_ALT : 0); }

- (void)paint:(UIButton *)b state:(int)s
{
    b.backgroundColor = s == STICKY_LOCKED ? [UIColor colorWithRed:0.85 green:0.45 blue:0.05 alpha:1]
                      : s == STICKY_ONCE ? [UIColor colorWithRed:0.20 green:0.45 blue:0.85 alpha:1]
                      : [UIColor colorWithWhite:0.92 alpha:1];
    [b setTitleColor:s ? [UIColor whiteColor] : [UIColor blackColor] forState:UIControlStateNormal];
    b.accessibilityValue = s == STICKY_LOCKED ? L(@"Locked") : s == STICKY_ONCE ? L(@"On") : L(@"Off");
}

// un tocco: vale per il tasto seguente; doppio tocco: bloccato; un altro tocco: spento
- (int)next:(int)s since:(CFAbsoluteTime *)at
{
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    int r = s == STICKY_OFF ? STICKY_ONCE : (s == STICKY_ONCE && now - *at < 0.4) ? STICKY_LOCKED : STICKY_OFF;
    *at = now;
    return r;
}

- (void)consumeModifiers
{
    if (_ctrlState == STICKY_ONCE) [self paint:_ctrl state:_ctrlState = STICKY_OFF];
    if (_altState == STICKY_ONCE) [self paint:_alt state:_altState = STICKY_OFF];
}

- (BOOL)repeats:(int)k { return (k >= OT_KEY_UP && k <= OT_KEY_RIGHT) || k == OT_KEY_DEL || k == OT_KEY_PGUP || k == OT_KEY_PGDN; }

- (void)fire:(NSArray *)k
{
    int code = [k[2] intValue];
    if (code > 0) [_delegate keyBar:self key:(ot_key)code];
    else if (code == 0) [_delegate keyBar:self text:k[0]];
    else if (code == -1) [self paint:_ctrl state:_ctrlState = [self next:_ctrlState since:&_ctrlAt]];
    else if (code == -2) [self paint:_alt state:_altState = [self next:_altState since:&_altAt]];
    else [_delegate keyBarPaste:self];
}

- (void)down:(UIButton *)b
{
    [self stop];
    _repeated = 0;
    if ([self repeats:[_keys[b.tag][2] intValue]])
        _timer = [NSTimer scheduledTimerWithTimeInterval:0.4 target:self selector:@selector(begin:) userInfo:_keys[b.tag] repeats:NO];
}
- (void)begin:(NSTimer *)t
{
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.07 target:self selector:@selector(again:) userInfo:t.userInfo repeats:YES];
}
- (void)again:(NSTimer *)t { _repeated = 1; [self fire:t.userInfo]; }
- (void)stop { [_timer invalidate]; _timer = nil; }
- (void)up:(UIButton *)b
{
    [self stop];
    if (!_repeated) [self fire:_keys[b.tag]];
}
- (void)hide { [self stop]; [_delegate keyBarHide:self]; }
- (void)willMoveToWindow:(UIWindow *)w { if (!w) [self stop]; }
@end
