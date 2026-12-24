// SPDX-License-Identifier: GPL-3.0-or-later
// Prova da riga di comando sul telefono (come mobile): test di motore e pty senza interfaccia, e velocità.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <unistd.h>
#include "ot_term.h"

int engine_main(void);
int pty_main(void);

static double now(void) { struct timeval tv; gettimeofday(&tv, NULL); return tv.tv_sec + tv.tv_usec / 1e6; }

static void speed(const char *name, const char *line)
{
    size_t l = strlen(line), size = 2 * 1024 * 1024, n = 0;
    char *d = malloc(size + l);
    while (n < size) { memcpy(d + n, line, l); n += l; }
    ot_term *t = ot_term_new(25, 53, 1000, NULL, NULL);
    double t0 = now();
    for (size_t i = 0; i < n; i += 4096) ot_term_write(t, d + i, n - i < 4096 ? n - i : 4096);
    printf("speed %-8s %.2f MB/s, history %zu KB\n", name, n / 1048576.0 / (now() - t0), ot_term_history_bytes(t) / 1024);
    ot_term_free(t);
    free(d);
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    alarm(240);
    int bad = engine_main();
    bad |= pty_main();
    speed("plain", "abcdefghij klmnopqrst uvwxyz 0123456789 abcdef\r\n");
    speed("color", "\033[1;31mabc\033[0m \033[38;5;120mdefgh\033[48;2;1;2;3mijk\033[m\r\n");
    speed("unicode", "àèìòù €∑√ ┌──┐ 中文字符 abc\r\n");
    printf("result: %s\n", bad ? "FAIL" : "ok");
    return bad;
}
