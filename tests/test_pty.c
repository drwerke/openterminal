// SPDX-License-Identifier: GPL-3.0-or-later
// Strato pty vero con una shell: ambiente, dimensioni, descrittori, Ctrl-C durante yes, 20 MB di output,
// chiusura e processi zombie. Gira anche sul telefono.
#include "ot_session.h"
#include "ot_term.h"
#include "check.h"
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/resource.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <unistd.h>

// sul telefono il flusso è più piccolo: un solo core a 600 MHz
#ifdef __arm__
#define FLOOD "3000000"
#define FLOOD_MIN 4000000
#else
#define FLOOD "15000000"
#define FLOOD_MIN 20000000
#endif

static double now(void) { struct timeval tv; gettimeofday(&tv, NULL); return tv.tv_sec + tv.tv_usec / 1e6; }
static void wake(void *c) {}
static ot_term *term;
static long total;
static char tail[4096];
static size_t tail_len;

static void pump(ot_session *s)
{
    char b[4096];
    size_t n = ot_session_read(s, b, sizeof b);
    if (!n) { usleep(2000); return; }
    total += (long)n;
    ot_term_write(term, b, n);
    size_t keep = n < 2000 ? n : 2000;
    if (tail_len + keep >= sizeof tail) { memmove(tail, tail + tail_len - 1000, 1000); tail_len = 1000; }
    memcpy(tail + tail_len, b + n - keep, keep);
    tail_len += keep;
    tail[tail_len] = 0;
}

static int wait_for(ot_session *s, const char *what, double seconds)
{
    double end = now() + seconds;
    while (now() < end) {
        pump(s);
        if (strstr(tail, what)) return 1;
    }
    return 0;
}

static void send(ot_session *s, const char *x) { tail_len = 0; tail[0] = 0; ot_session_write(s, x, strlen(x)); }

static long rss_kb(void)
{
    struct rusage u;
    getrusage(RUSAGE_SELF, &u);
#ifdef __APPLE__
    return u.ru_maxrss / 1024;
#else
    return u.ru_maxrss;
#endif
}

static ot_session *start(const char *shell)
{
    char err[100];
    ot_spawn sp = { shell, NULL, 24, 80 };
    ot_session *s = ot_session_start(&sp, wake, NULL, err, sizeof err);
    if (!s) { printf("start: %s\n", err); exit(1); }
    return s;
}

int main(void)
{
    term = ot_term_new(24, 80, 1000, NULL, NULL);
    int leak = open("/dev/null", O_RDONLY);   // non deve arrivare alla shell
    dup2(leak, 57);
    signal(SIGPIPE, SIG_IGN);                 // nella shell deve tornare normale
    signal(SIGINT, SIG_IGN);

    ot_session *s = start("/bin/bash");
    send(s, "export PS1='$ '; stty -echo\n");
    wait_for(s, "$ ", 5);
    send(s, "echo T=$TERM L=$LANG S=$0 H=$((6*7))\n");
    CHECK(wait_for(s, "H=42", 5) && strstr(tail, "T=xterm-256color") && strstr(tail, "L=en_US.UTF-8") && strstr(tail, "S=-bash"));
    send(s, "stty size; echo end1\n");
    CHECK(wait_for(s, "end1\r\n", 5) && strstr(tail, "24 80"));
    ot_session_resize(s, 40, 53);
    send(s, "stty size; echo end2\n");
    CHECK(wait_for(s, "end2\r\n", 5) && strstr(tail, "40 53"));
    send(s, "(exec 2>/dev/null; : <&57) 2>/dev/null && echo fd=open || echo fd=closed\n");
    CHECK(wait_for(s, "fd=closed", 5));

    // Ctrl-C durante yes, con un consumatore lento
    send(s, "yes\n");
    for (int i = 0; i < 100; i++) { pump(s); usleep(3000); }
    double t0 = now();
    ot_session_write(s, "\003", 1);
    tail_len = 0;
    ot_session_write(s, "echo stop$((1+1))ped\n", strlen("echo stop$((1+1))ped\n"));
    int stopped = wait_for(s, "stop2ped", 10);
    double dt = now() - t0;
    CHECK(stopped);
    CHECK(dt < 3);
    printf("ctrl-c after yes: %.0f ms\n", dt * 1000);

    // 20 MB (4 sul telefono), memoria limitata
    long before = rss_kb(), had = total;
    t0 = now();
    send(s, "head -c " FLOOD " /dev/zero | base64; echo do$((1+1))ne\n");
    CHECK(wait_for(s, "do2ne", 90));
    double secs = now() - t0;
    long bytes = total - had, grown = rss_kb() - before;
    CHECK(bytes > FLOOD_MIN);
#ifndef __SANITIZE_ADDRESS__
    CHECK(grown < 8 * 1024);
#endif
    printf("flood: %ld bytes in %.2f s (%.1f MB/s), max rss +%ld KB, history %zu KB\n",
           bytes, secs, bytes / 1e6 / secs, grown, ot_term_history_bytes(term) / 1024);

    // senza consumatore la shell si ferma (contropressione) e l'anello non cresce
    send(s, "head -c 3000000 /dev/zero | tr '\\0' x; echo\n");
    usleep(500000);
    had = total;
    double end = now() + 0.3;
    while (now() < end) pump(s);
    CHECK(total - had >= OT_RING_SIZE);
    ot_session_write(s, "\003", 1);

    // fine del processo
    send(s, "\nexit 3\n");
    int st = 0, done = 0;
    for (end = now() + 5; now() < end && !done; ) { pump(s); done = ot_session_finished(s, &st); }
    CHECK(done && WIFEXITED(st) && WEXITSTATUS(st) == 3);
    ot_session_close(s);

    // chiusura con un processo in primo piano: SIGHUP al gruppo
    s = start("/bin/bash");
    pid_t shell = ot_session_pid(s);
    send(s, "stty -echo; echo ready$((1+1)); sleep 30\n");
    CHECK(wait_for(s, "ready2", 5));
    usleep(200000);
    ot_session_close(s);
    // una shell che ignora SIGHUP e TERM viene uccisa
    s = start("/bin/bash");
    send(s, "trap '' HUP TERM; echo ready$((1+1))\n");
    CHECK(wait_for(s, "ready2", 5));
    pid_t stubborn = ot_session_pid(s);
    ot_session_close(s);

    // figlio di una shell che tiene aperto il pty
    s = start("/bin/sh");
    send(s, "sleep 4 & exit\n");
    done = 0;
    for (end = now() + 3; now() < end && !done; ) { pump(s); done = ot_session_finished(s, &st); }
    CHECK(done);
    ot_session_close(s);

    // shell inesistente: ripiego
    s = start("/nonexistent");
    send(s, "echo ok$((1+1))\n");
    CHECK(wait_for(s, "ok2", 5));
    ot_session_close(s);

    for (end = now() + 5; now() < end && ot_sessions_alive(); ) usleep(10000);
    CHECK(ot_sessions_alive() == 0);
    CHECK(kill(shell, 0) != 0 && kill(stubborn, 0) != 0);
    CHECK(waitpid(-1, NULL, WNOHANG) < 0 && errno == ECHILD);
    ot_term_free(term);
    return SUMMARY("pty");
}
