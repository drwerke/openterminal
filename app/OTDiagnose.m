// SPDX-License-Identifier: GPL-3.0-or-later
#import "OTDiagnose.h"
#import "OTRenderer.h"
#include "ot_session.h"
#include <unistd.h>

static void wake(void *c) {}

static BOOL wait_for(ot_session *s, ot_term *t, const char *needle, double seconds)
{
    CFAbsoluteTime end = CFAbsoluteTimeGetCurrent() + seconds;
    char buf[4096];
    while (CFAbsoluteTimeGetCurrent() < end) {
        size_t n = ot_session_read(s, buf, sizeof buf);
        if (!n) { usleep(5000); continue; }
        ot_term_write(t, buf, n);
        char *all = ot_term_copy(t, 0, 0, ot_term_history(t) + ot_term_rows(t) - 1, ot_term_cols(t) - 1);
        BOOL hit = all && strstr(all, needle);
        free(all);
        if (hit) return YES;
    }
    return NO;
}

int OTRunDiagnose(void)
{
    NSMutableString *r = [NSMutableString stringWithString:@"OpenTerminal diagnose\n"];
    int bad = 0;
    [r appendFormat:@"term: %s\n", ot_default_term()];
    ot_term *t = ot_term_new(25, 53, 1000, NULL, NULL);
    ot_spawn sp = { NULL, NULL, 25, 53 };
    char err[128] = "";
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    ot_session *s = ot_session_start(&sp, wake, NULL, err, sizeof err);
    if (!s) {
        [r appendFormat:@"shell start: FAIL (%s)\n", err];
        bad = 1;
    } else {
        const char *cmd = "echo OT_$((6*7))\n";
        ot_session_write(s, cmd, strlen(cmd));
        BOOL ok = wait_for(s, t, "OT_42", 20);
        bad |= !ok;
        [r appendFormat:@"shell answers: %s in %.0f ms\n", ok ? "ok" : "FAIL", (CFAbsoluteTimeGetCurrent() - t0) * 1000];
        ot_session_close(s);
        while (ot_sessions_alive()) usleep(10000);
    }
    // interpretazione: 1 MB di testo colorato
    NSMutableData *d = [NSMutableData data];
    for (int i = 0; [d length] < 1024 * 1024; i++) {
        char line[96];
        int n = snprintf(line, sizeof line, "\033[3%dm%06d abcdefghij klmnopqrst uvwxyz 0123456789\033[0m\r\n", i % 8, i);
        [d appendBytes:line length:(NSUInteger)n];
    }
    t0 = CFAbsoluteTimeGetCurrent();
    ot_term_write(t, [d bytes], [d length]);
    [r appendFormat:@"parse: %.2f MB/s, history %zu KB\n", [d length] / 1048576.0 / (CFAbsoluteTimeGetCurrent() - t0),
                    ot_term_history_bytes(t) / 1024];
    // disegno fuori schermo di uno schermo pieno
    OTRenderer *ren = [[OTRenderer alloc] initWithFont:@"DejaVu Sans Mono" size:10 scale:1 theme:&OTThemes[0]];
    int w = 320, h = (int)ren.cellHeight;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)w, (size_t)h, 8, 0, cs,
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    ot_cell cells[53];
    t0 = CFAbsoluteTimeGetCurrent();
    for (int f = 0; f < 30; f++)
        for (int row = 0; row < 25; row++) {
            ot_term_get_line(t, ot_term_history(t) + row, cells, 53);
            [ren drawCells:cells cols:53 context:ctx width:w cursor:-1 style:0 selFrom:-1 selTo:-1];
        }
    double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000 / 30;
    size_t lit = 0;
    const uint32_t *px = CGBitmapContextGetData(ctx);
    for (int i = 0; px && i < w * h; i++) lit += (px[i] & 0xffffff) != 0;
    ot_term_get_line(t, ot_term_history(t), cells, 53);
    [ren drawCells:cells cols:53 context:ctx width:w cursor:-1 style:0 selFrom:-1 selTo:-1];
    for (int i = 0; px && i < w * h; i++) lit += (px[i] & 0xffffff) != 0;
    bad |= !lit;
    [r appendFormat:@"draw: %s, full screen 53x25 in %.1f ms\n", lit ? "ok" : "FAIL (nothing drawn)", ms];
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    ot_term_free(t);
    [r appendString:bad ? @"result: FAIL\n" : @"result: ok\n"];
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/openterminal-diagnose.txt"];
    [r writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    fputs([r UTF8String], stdout);
    return bad;
}
