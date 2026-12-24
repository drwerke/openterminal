// SPDX-License-Identifier: GPL-3.0-or-later
// Schede, disposizione attorno alla tastiera, campanella e conferma per incollare.
#import "OTRootViewController.h"
#import "OTSettingsViewController.h"
#import "OTSettings.h"
#import "OTTerminalView.h"
#import <AudioToolbox/AudioToolbox.h>
#import <QuartzCore/QuartzCore.h>

#define BAR 36
#define MAX_TABS 8

@interface OTRootViewController () <OTSessionDelegate, OTTerminalViewDelegate, UIAlertViewDelegate>
@end

@implementation OTRootViewController {
    UIView *_bar;
    UIScrollView *_tabs;
    UIButton *_add, *_gear, *_kbd;
    OTTerminalView *_term;
    NSMutableArray *_sessions;
    NSInteger _current;
    int _number;
    CGFloat _keyboard;
    NSString *_pendingPaste;
}

- (UIButton *)barButton:(NSString *)title label:(NSString *)label action:(SEL)action
{
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    b.showsTouchWhenHighlighted = YES;
    b.accessibilityLabel = label;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    _sessions = [NSMutableArray array];
    _bar = [[UIView alloc] initWithFrame:CGRectZero];
    _bar.backgroundColor = [UIColor colorWithWhite:0.18 alpha:1];
    _tabs = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _tabs.showsHorizontalScrollIndicator = NO;
    _tabs.scrollsToTop = NO;
    _add = [self barButton:@"+" label:L(@"New tab") action:@selector(newTab)];
    _gear = [self barButton:@"⚙" label:L(@"Settings") action:@selector(settings)];
    _kbd = [self barButton:@"⌨" label:L(@"Show or hide keyboard") action:@selector(toggleKeyboard)];
    for (UIView *v in @[ _tabs, _add, _kbd, _gear ]) [_bar addSubview:v];
    _term = [[OTTerminalView alloc] initWithFrame:CGRectZero];
    _term.terminalDelegate = self;
    OTKeyBar *keys = [[OTKeyBar alloc] initWithFrame:CGRectMake(0, 0, 320, OT_ISPAD ? 46 : 36)];
    keys.delegate = _term;
    _term.keyBar = keys;
    [self.view addSubview:_term];
    [self.view addSubview:_bar];
    NSNotificationCenter *n = [NSNotificationCenter defaultCenter];
    [n addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillShowNotification object:nil];
    [n addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillHideNotification object:nil];
    [n addObserver:self selector:@selector(applySettings) name:OTSettingsChanged object:nil];
    [self applySettings];
}

- (void)applySettings
{
    _term.renderer = [[OTRenderer alloc] initWithFont:[OTSettings string:@"font"] size:[OTSettings integer:@"fontSize"]
                                                scale:[UIScreen mainScreen].scale theme:[OTSettings theme]];
    for (OTSession *s in _sessions) ot_term_set_scrollback(s.term, (int)[OTSettings integer:@"scrollback"]);
    [UIApplication sharedApplication].idleTimerDisabled = [OTSettings integer:@"keepAwake"] != 0;
    [self resizeSessions];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    [self layout];
    if (![_sessions count]) [self newTab];
    [_term becomeFirstResponder];
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    [self layout];
}

- (void)layout
{
    CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;
    // da iOS 7 la vista passa sotto la barra di stato
    CGFloat top = [[[UIDevice currentDevice] systemVersion] intValue] >= 7 ? 20 : 0;
    _bar.frame = CGRectMake(0, top, w, BAR);
    _gear.frame = CGRectMake(w - 40, 0, 40, BAR);
    _kbd.frame = CGRectMake(w - 80, 0, 40, BAR);
    _add.frame = CGRectMake(w - 118, 0, 38, BAR);
    _tabs.frame = CGRectMake(0, 0, w - 118, BAR);
    _term.frame = CGRectMake(0, top + BAR, w, MAX(20, h - top - BAR - _keyboard));
    [self resizeSessions];
    [self layoutTabs];
}

- (void)keyboard:(NSNotification *)n
{
    _keyboard = 0;
    if ([n.name isEqualToString:UIKeyboardWillShowNotification]) {
        CGRect r = [self.view convertRect:[n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue] fromView:nil];
        CGRect i = CGRectIntersection(r, self.view.bounds);
        _keyboard = CGRectIsNull(i) ? 0 : i.size.height;
    }
    [self layout];
}

- (void)resizeSessions
{
    if (!_term.renderer || _term.bounds.size.width < 10) return;
    int rows, cols;
    [_term getRows:&rows cols:&cols];
    for (OTSession *s in _sessions)
        if (rows != ot_term_rows(s.term) || cols != ot_term_cols(s.term)) [s resizeRows:rows cols:cols];
    [_term refresh];
}

// ---- schede ----

- (OTSession *)session { return _current < (NSInteger)[_sessions count] ? _sessions[_current] : nil; }

- (void)newTab
{
    if ([_sessions count] >= MAX_TABS) return;
    int rows, cols;
    [_term getRows:&rows cols:&cols];
    OTSession *s = [[OTSession alloc] initWithRows:rows cols:cols number:++_number];
    if (!s) return;
    s.delegate = self;
    [_sessions addObject:s];
    [self selectTab:[_sessions count] - 1];
}

- (void)selectTab:(NSInteger)i
{
    _current = i;
    _term.session = [self session];
    [self layoutTabs];
}

- (void)closeTab:(NSInteger)i
{
    if (i >= (NSInteger)[_sessions count]) return;
    OTSession *s = _sessions[i];
    s.delegate = nil;
    [s close];
    [_sessions removeObjectAtIndex:i];
    if (![_sessions count]) {
        _number = 0;
        [self newTab];
    } else {
        [self selectTab:MIN(_current > i ? _current - 1 : _current, (NSInteger)[_sessions count] - 1)];
    }
}

- (void)layoutTabs
{
    for (UIView *v in [_tabs.subviews copy])
        if ([v isKindOfClass:[UIButton class]]) [v removeFromSuperview];
    NSUInteger n = [_sessions count];
    if (!n) return;
    CGFloat w = MAX(96, MIN(180, _tabs.bounds.size.width / n)), x = 0;
    for (NSUInteger i = 0; i < n; i++) {
        OTSession *s = _sessions[i];
        BOOL sel = (NSInteger)i == _current;
        UIColor *back = [UIColor colorWithWhite:sel ? 0.42 : 0.24 alpha:1];
        UIButton *b = [self barButton:s.title label:s.title action:@selector(tabTapped:)];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:13];
        b.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        b.titleEdgeInsets = UIEdgeInsetsMake(0, 6, 0, sel ? 30 : 6);
        b.backgroundColor = back;
        b.tag = (NSInteger)i;
        b.frame = CGRectMake(x + 1, 3, w - 2, BAR - 3);
        if (sel) b.accessibilityTraits |= UIAccessibilityTraitSelected;
        [_tabs addSubview:b];
        if (sel) {
            UIButton *c = [self barButton:@"×" label:L(@"Close tab") action:@selector(closeTapped:)];
            c.tag = (NSInteger)i;
            c.frame = CGRectMake(x + w - 33, 3, 32, BAR - 3);
            [_tabs addSubview:c];
        }
        x += w;
    }
    _tabs.contentSize = CGSizeMake(x, BAR);
    [_tabs scrollRectToVisible:CGRectMake(_current * w, 0, w, BAR) animated:NO];
}

- (void)tabTapped:(UIButton *)b { [self selectTab:b.tag]; }

- (void)closeTapped:(UIButton *)b
{
    OTSession *s = _sessions[b.tag];
    if (s.finished) { [self closeTab:b.tag]; return; }
    UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Close this tab?") message:L(@"The programs running in it will be ended.")
                                               delegate:self cancelButtonTitle:L(@"Cancel") otherButtonTitles:L(@"Close"), nil];
    a.tag = 100 + b.tag;
    [a show];
}

- (void)toggleKeyboard
{
    if ([_term isFirstResponder]) [_term resignFirstResponder];
    else [_term becomeFirstResponder];
}

- (void)settings
{
    [_term resignFirstResponder];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[[OTSettingsViewController alloc] init]];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

// ---- deleghe ----

- (void)sessionDidUpdate:(OTSession *)s { if (s == [self session]) [_term refresh]; }
- (void)sessionTitleChanged:(OTSession *)s { [self layoutTabs]; }

- (void)sessionBell:(OTSession *)s
{
    NSInteger mode = [OTSettings integer:@"bell"];
    static CFAbsoluteTime last;
    if (!mode || s != [self session] || CFAbsoluteTimeGetCurrent() - last < 0.5) return;
    last = CFAbsoluteTimeGetCurrent();
    if (mode == 2) {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
    } else {
        UIView *flash = [[UIView alloc] initWithFrame:_term.frame];
        flash.backgroundColor = [UIColor grayColor];
        flash.alpha = 0.5;
        flash.userInteractionEnabled = NO;
        [self.view addSubview:flash];
        [UIView animateWithDuration:0.25 animations:^{ flash.alpha = 0; } completion:^(BOOL f) { [flash removeFromSuperview]; }];
    }
}

- (void)terminalViewClose:(OTTerminalView *)v { [self closeTab:_current]; }

- (void)terminalView:(OTTerminalView *)v zoomTo:(int)size
{
    if (size != [OTSettings integer:@"fontSize"]) [OTSettings setInteger:size forKey:@"fontSize"];
}

- (void)terminalViewPaste:(OTTerminalView *)v
{
    NSString *s = [UIPasteboard generalPasteboard].string;
    if (![s length]) return;
    NSUInteger lines = 0;
    for (NSUInteger i = 0; i < [s length]; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == '\n' || (c == '\r' && !(i + 1 < [s length] && [s characterAtIndex:i + 1] == '\n'))) lines++;
    }
    if (!lines) { [v pasteString:s]; return; }
    unichar end = [s characterAtIndex:[s length] - 1];
    if (end != '\n' && end != '\r') lines++;
    _pendingPaste = s;
    // il contenuto non viene mostrato
    UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Paste text with new lines?")
        message:[NSString stringWithFormat:L(@"Lines: %d. The shell may run them at once."), (int)lines]
        delegate:self cancelButtonTitle:L(@"Cancel") otherButtonTitles:L(@"Paste"), nil];
    a.tag = 1;
    [a show];
}

- (void)alertView:(UIAlertView *)a clickedButtonAtIndex:(NSInteger)i
{
    BOOL yes = i != a.cancelButtonIndex;
    if (a.tag == 1) {
        if (yes) [_term pasteString:_pendingPaste];
        _pendingPaste = nil;
    } else if (a.tag >= 100 && yes) {
        [self closeTab:a.tag - 100];
    }
    [_term becomeFirstResponder];
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations
{
    return OT_ISPAD ? UIInterfaceOrientationMaskAll : UIInterfaceOrientationMaskAllButUpsideDown;
}
- (BOOL)shouldAutorotate { return YES; }
@end
