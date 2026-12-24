// SPDX-License-Identifier: GPL-3.0-or-later
// Ingresso casuale (byte e sequenze plausibili) con ridimensionamenti, sotto ASan e UBSan.
#include "ot_term.h"
#include "check.h"
#include <time.h>

static void sink(void *c, const char *s, size_t n) {}
static unsigned long long seed = 1;
static unsigned rnd(unsigned n) { seed = seed * 6364136223846793005ULL + 1442695040888963407ULL; return (unsigned)(seed >> 33) % n; }

int main(int argc, char **argv)
{
    static const char *const bits[] = { "\033[", "\033]", "\033P", "\033", "?", ";", "1", "9", "99999999999", "0", "h", "l",
        "m", "r", "J", "K", "H", "b", "@", "P", "L", "M", "X", "S", "T", "1049", "2004", "1000", "38", "5", "2", ":",
        "\007", "\r", "\n", "\t", "\b", "abc", "中", "é", "\xcc\x81", "\xf0\x9f\x98\x80", "\033[?69h", "s", "$", "'", " ",
        "q", "p", "#8", "(0", "\x0e", "\x0f", "\033c", "\033[!p", "t", "\"", "{", "}", "n", "c", ">", "=", "`", "d", "G" };
    ot_callbacks cb = { sink, NULL, NULL };
    double seconds = argc > 1 ? atof(argv[1]) : 20;
    time_t end = time(NULL) + (time_t)seconds;
    long first = argc > 2 ? atol(argv[2]) : 0, rounds = first;
    for (; time(NULL) < end; rounds++) {
        seed = (unsigned long long)rounds * 2654435761u + 7;
        ot_term *t = ot_term_new(1 + rnd(30), 2 + rnd(90), rnd(200), &cb, NULL);
        for (int step = 0; step < 600; step++) {
            char buf[512];
            size_t n = 0, want = rnd(200);
            while (n < want) {
                if (rnd(20) == 0) buf[n++] = (char)rnd(256);
                else {
                    const char *p = bits[rnd(sizeof bits / sizeof *bits)];
                    size_t l = strlen(p);
                    memcpy(buf + n, p, l);
                    n += l;
                }
            }
            ot_term_write(t, buf, n);
            if (rnd(15) == 0) ot_term_resize(t, 1 + rnd(40), 2 + rnd(100));
            if (rnd(30) == 0) {
                char *s = ot_term_copy(t, rnd(300), rnd(100), rnd(300), rnd(100));
                free(s);
                ot_term_key(t, (ot_key)(1 + rnd(26)), rnd(8));
                ot_term_paste(t, buf, n);
                ot_term_click(t, rnd(40), rnd(100));
            }
        }
        ot_term_free(t);
    }
    printf("fuzz: %ld terminals, no errors\n", rounds - first);
    return 0;
}
