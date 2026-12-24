// SPDX-License-Identifier: GPL-3.0-or-later
#import "OTSession.h"
#import "OTSettings.h"
#include "ot_session.h"

#define FRAME (1.0 / 30)
#define BUDGET 0.012     // lettura per fotogramma: il resto resta a disegno e tocchi

@interface OTSession ()
- (void)schedule;
- (void)send:(const char *)bytes length:(size_t)len;
@end

static void out_cb(void *c, const char *s, size_t n) { [(__bridge OTSession *)c send:s length:n]; }
static void bell_cb(void *c);
static void title_cb(void *c, const char *s);

static void wake_cb(void *ctx)
{
    OTSession *me = (__bridge OTSession *)ctx;
    dispatch_async(dispatch_get_main_queue(), ^{ [me schedule]; });
}

@implementation OTSession {
    ot_session *_pty;
    CFAbsoluteTime _last;
    BOOL _scheduled, _closed, _rang, _retitled;
    NSString *_programTitle;
    int _number;
}

static void bell_cb(void *c) { ((__bridge OTSession *)c)->_rang = YES; }
static void title_cb(void *c, const char *s)
{
    OTSession *me = (__bridge OTSession *)c;
    NSString *t = [NSString stringWithUTF8String:s];
    if (t == me->_programTitle || [t isEqualToString:me->_programTitle]) return;
    me->_programTitle = t;
    me->_retitled = YES;
}

- (id)initWithRows:(int)rows cols:(int)cols number:(int)number
{
    if (!(self = [super init])) return nil;
    _number = number;
    static const ot_callbacks cbs = { out_cb, bell_cb, title_cb };
    _term = ot_term_new(rows, cols, (int)[OTSettings integer:@"scrollback"], &cbs, (__bridge void *)self);
    if (!_term) return nil;
    NSString *shell = [OTSettings string:@"shell"];
    ot_spawn sp = { [shell UTF8String], NULL, ot_term_rows(_term), ot_term_cols(_term) };
    char err[128];
    _pty = ot_session_start(&sp, wake_cb, (__bridge void *)self, err, sizeof err);
    if (!_pty) {
        NSString *m = [NSString stringWithFormat:@"%@\r\n%s\r\n", L(@"Cannot start the shell."), err];
        ot_term_write(_term, [m UTF8String], strlen([m UTF8String]));
        _finished = YES;
    }
    return self;
}

- (NSString *)title
{
    return [_programTitle length] ? _programTitle : [NSString stringWithFormat:@"%@ %d", L(@"Shell"), _number];
}

- (void)send:(const char *)bytes length:(size_t)len
{
    if (_pty) ot_session_write(_pty, bytes, len);
}

- (void)resizeRows:(int)rows cols:(int)cols
{
    ot_term_resize(_term, rows, cols);
    if (_pty) ot_session_resize(_pty, ot_term_rows(_term), ot_term_cols(_term));
}

- (void)schedule
{
    if (_scheduled || _closed || !_pty) return;
    _scheduled = YES;
    CFTimeInterval wait = _last + FRAME - CFAbsoluteTimeGetCurrent();
    if (wait < 0 || wait > FRAME) wait = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(),
                   ^{ [self pump]; });
}

- (void)pump
{
    _scheduled = NO;
    if (_closed || !_pty) return;
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    char buf[4096];
    size_t n;
    do {
        n = ot_session_read(_pty, buf, sizeof buf);
        if (n) ot_term_write(_term, buf, n);
    } while (n && CFAbsoluteTimeGetCurrent() - start < BUDGET);
    _last = CFAbsoluteTimeGetCurrent();
    if (!n && ot_session_finished(_pty, NULL)) {
        ot_session_close(_pty);
        _pty = NULL;
        _finished = YES;
        NSString *m = [NSString stringWithFormat:@"\033[0m\r\n[%@]\r\n%@\r\n", L(@"Process completed"), L(@"Tap to close.")];
        ot_term_write(_term, [m UTF8String], strlen([m UTF8String]));
    } else if (n) {
        [self schedule];
    }
    if (_retitled) {
        _retitled = NO;
        [_delegate sessionTitleChanged:self];
    }
    if (_rang) {
        _rang = NO;
        [_delegate sessionBell:self];
    }
    [_delegate sessionDidUpdate:self];
}

- (void)close
{
    _closed = YES;
    if (_pty) ot_session_close(_pty);
    _pty = NULL;
}

- (void)dealloc
{
    if (_pty) ot_session_close(_pty);
    ot_term_free(_term);
}
@end
