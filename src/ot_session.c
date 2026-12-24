// SPDX-License-Identifier: GPL-3.0-or-later
#include "ot_session.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <pwd.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <sys/time.h>
#include <unistd.h>

struct ot_session {
    int fd, wake_pipe[2];
    pid_t pid;
    pthread_mutex_t lock;
    ot_wake_fn wake;
    void *ctx;
    char ring[OT_RING_SIZE];
    size_t head, len;
    char *in;
    size_t in_len, in_cap;
    int notified, closing, reaped, eof, status;
};

static int alive;
static pthread_mutex_t alive_lock = PTHREAD_MUTEX_INITIALIZER;

static void count(int d)
{
    pthread_mutex_lock(&alive_lock);
    alive += d;
    pthread_mutex_unlock(&alive_lock);
}

int ot_sessions_alive(void)
{
    pthread_mutex_lock(&alive_lock);
    int n = alive;
    pthread_mutex_unlock(&alive_lock);
    return n;
}

static long long now_ms(void)
{
    struct timespec ts;
#if defined(__APPLE__)
    // clock_gettime non c'è su iOS 6
    struct timeval tv;
    gettimeofday(&tv, NULL);
    ts.tv_sec = tv.tv_sec;
    ts.tv_nsec = tv.tv_usec * 1000L;
#else
    clock_gettime(CLOCK_MONOTONIC, &ts);
#endif
    return (long long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

const char *ot_default_term(void)
{
    static const char *const names[] = { "xterm-256color", "xterm-color", "xterm", "vt100" };
    static const char *const dirs[] = { "/usr/share/terminfo", "/lib/terminfo", "/etc/terminfo", "/usr/lib/terminfo" };
    char path[128];
    for (size_t n = 0; n < sizeof names / sizeof *names; n++)
        for (size_t d = 0; d < sizeof dirs / sizeof *dirs; d++) {
            // sottocartella con la lettera (ncurses di saurik) o col suo codice (filesystem senza maiuscole)
            snprintf(path, sizeof path, "%s/%c/%s", dirs[d], names[n][0], names[n]);
            if (access(path, R_OK) == 0) return names[n];
            snprintf(path, sizeof path, "%s/%02x/%s", dirs[d], names[n][0], names[n]);
            if (access(path, R_OK) == 0) return names[n];
        }
    return "vt100";
}

static void set_cloexec(int fd) { fcntl(fd, F_SETFD, FD_CLOEXEC); }
static void set_nonblock(int fd) { fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK); }

// Nel figlio, dopo fork in un processo con più thread: solo chiamate sicure nei gestori di segnale.
static void child(const char *tty, int max_fd, char *const *shells, char *const *argv0s, char *const *envp,
                  const char *home, const struct winsize *ws)
{
    setsid();
    int s = open(tty, O_RDWR);
    if (s < 0) _exit(126);
#ifdef TIOCSCTTY
    ioctl(s, TIOCSCTTY, 0);
#endif
    ioctl(s, TIOCSWINSZ, ws);
#ifdef IUTF8
    struct termios tio;
    if (tcgetattr(s, &tio) == 0) {
        tio.c_iflag |= IUTF8;
        tcsetattr(s, TCSANOW, &tio);
    }
#endif
    dup2(s, 0);
    dup2(s, 1);
    dup2(s, 2);
    for (int fd = 3; fd < max_fd; fd++) close(fd);
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_handler = SIG_DFL;
    for (int i = 1; i < NSIG; i++) sigaction(i, &sa, NULL);
    sigset_t none;
    sigemptyset(&none);
    sigprocmask(SIG_SETMASK, &none, NULL);
    if (chdir(home) != 0 && chdir("/") != 0) _exit(126);
    for (int i = 0; shells[i]; i++) {
        char *argv[] = { argv0s[i], NULL };
        execve(shells[i], argv, envp);
    }
    static const char msg[] = "openterminal: cannot start a shell\r\n";
    if (write(2, msg, sizeof msg - 1) < 0) _exit(127);
    _exit(127);
}

static void notify(ot_session *s)
{
    if (!s->notified && !s->closing && s->wake) {
        s->notified = 1;
        s->wake(s->ctx);
    }
}

static void reap(ot_session *s)
{
    int st;
    if (!s->reaped && waitpid(s->pid, &st, WNOHANG) == s->pid) {
        s->reaped = 1;
        s->status = st;
    }
}

static void hang_up(ot_session *s)
{
    pid_t fg = tcgetpgrp(s->fd);
    if (fg > 1 && fg != getpgrp()) kill(-fg, SIGHUP);
    if (!s->reaped) {
        kill(-s->pid, SIGHUP);
        kill(-s->pid, SIGCONT);
    }
}

static void *reader(void *arg)
{
    ot_session *s = arg;
    long long exit_at = 0;
    int hup = 0;   // lato shell chiuso
    pthread_mutex_lock(&s->lock);
    while (!s->closing) {
        reap(s);
        if (s->reaped && !exit_at) exit_at = now_ms();
        struct pollfd p[2] = { { s->wake_pipe[0], POLLIN, 0 }, { -1, 0, 0 } };
        if (!s->eof && !hup) {
            if (s->len < OT_RING_SIZE) p[1].events |= POLLIN;
            if (s->in_len) p[1].events |= POLLOUT;
            if (p[1].events) p[1].fd = s->fd;
        }
        int timeout = s->eof ? -1 : exit_at || hup ? 20 : 250;
        pthread_mutex_unlock(&s->lock);
        int r = poll(p, 2, timeout);
        pthread_mutex_lock(&s->lock);
        if (r > 0 && (p[0].revents & POLLIN)) {
            char junk[64];
            while (read(s->wake_pipe[0], junk, sizeof junk) > 0) {}
        }
        if (s->closing) break;
        int got = 0;
        if (r > 0 && (p[1].revents & (POLLIN | POLLHUP | POLLERR)) && s->len < OT_RING_SIZE) {
            size_t tail = (s->head + s->len) % OT_RING_SIZE;
            size_t room = OT_RING_SIZE - s->len;
            if (room > OT_RING_SIZE - tail) room = OT_RING_SIZE - tail;
            ssize_t n = read(s->fd, s->ring + tail, room);   // non bloccante
            if (n > 0) {
                s->len += (size_t)n;
                got = 1;
                notify(s);
            } else if (n == 0 || (errno != EAGAIN && errno != EINTR)) {
                hup = 1;
            }
        }
        if (r > 0 && (p[1].revents & POLLOUT) && s->in_len) {
            ssize_t n = write(s->fd, s->in, s->in_len > 512 ? 512 : s->in_len);
            if (n > 0) {
                s->in_len -= (size_t)n;
                memmove(s->in, s->in + n, s->in_len);
            }
        }
        // finito: processo raccolto e niente altro da leggere (o un nipote tiene aperto il pty da un secondo)
        reap(s);
        if (!s->eof && s->reaped && ((hup && !got) || (exit_at && !got && now_ms() - exit_at > 200) ||
                                     (exit_at && now_ms() - exit_at > 1000))) {
            s->eof = 1;
            s->notified = 0;
            notify(s);
        }
        if (hup && !s->reaped) {   // POLLHUP continuo: non girare a vuoto
            pthread_mutex_unlock(&s->lock);
            usleep(10000);
            pthread_mutex_lock(&s->lock);
        }
    }
    reap(s);
    hang_up(s);
    close(s->fd);
    pthread_mutex_unlock(&s->lock);
    for (int i = 0; i < 100 && !s->reaped; i++) {
        usleep(10000);
        reap(s);
    }
    if (!s->reaped) {
        kill(-s->pid, SIGKILL);
        kill(s->pid, SIGKILL);
        while (waitpid(s->pid, NULL, 0) < 0 && errno == EINTR) {}
    }
    close(s->wake_pipe[0]);
    close(s->wake_pipe[1]);
    pthread_mutex_destroy(&s->lock);
    free(s->in);
    free(s);
    count(-1);
    return NULL;
}

static void poke(ot_session *s)
{
    char c = 0;
    if (write(s->wake_pipe[1], &c, 1) < 0) { /* piena: il thread è già da svegliare */ }
}

ot_session *ot_session_start(const ot_spawn *sp, ot_wake_fn wake, void *ctx, char *err, size_t errlen)
{
    const char *what = "memory";
    ot_session *s = calloc(1, sizeof *s);
    if (!s) goto fail;
    s->wake = wake;
    s->ctx = ctx;
    s->fd = s->wake_pipe[0] = s->wake_pipe[1] = -1;

    what = "pty";
    s->fd = posix_openpt(O_RDWR | O_NOCTTY);
    if (s->fd < 0 || grantpt(s->fd) || unlockpt(s->fd)) goto fail;
    const char *name = ptsname(s->fd);
    if (!name) goto fail;
    char tty[128];
    snprintf(tty, sizeof tty, "%s", name);
    set_cloexec(s->fd);
    set_nonblock(s->fd);
    what = "pipe";
    if (pipe(s->wake_pipe)) goto fail;
    for (int i = 0; i < 2; i++) {
        set_cloexec(s->wake_pipe[i]);
        set_nonblock(s->wake_pipe[i]);
    }

    // tutto ciò che serve al figlio si prepara prima di fork
    struct passwd *pw = getpwuid(getuid());
    const char *home = pw && pw->pw_dir && *pw->pw_dir ? pw->pw_dir : "/var/mobile";
    const char *user = pw && pw->pw_name ? pw->pw_name : "mobile";
    char *shells[5] = { 0 }, *argv0s[5] = { 0 };
    char sh[4][256], a0[4][260];
    const char *want[4] = { sp->shell, pw ? pw->pw_shell : NULL, "/bin/bash", "/bin/sh" };
    int ns = 0;
    for (int i = 0; i < 4; i++) {
        struct stat st;
        if (!want[i] || want[i][0] != '/' || strlen(want[i]) >= sizeof sh[0] || access(want[i], X_OK) ||
            stat(want[i], &st) || !S_ISREG(st.st_mode))
            continue;
        snprintf(sh[ns], sizeof sh[ns], "%s", want[i]);
        snprintf(a0[ns], sizeof a0[ns], "-%s", strrchr(want[i], '/') + 1);
        shells[ns] = sh[ns];
        argv0s[ns] = a0[ns];
        ns++;
    }
    what = "no shell";
    if (!ns) { errno = ENOENT; goto fail; }
    char env[10][300];
    int ne = 0;
    snprintf(env[ne++], 300, "HOME=%s", home);
    snprintf(env[ne++], 300, "USER=%s", user);
    snprintf(env[ne++], 300, "LOGNAME=%s", user);
    snprintf(env[ne++], 300, "SHELL=%s", shells[0]);
    snprintf(env[ne++], 300, "TERM=%s", sp->term ? sp->term : ot_default_term());
    snprintf(env[ne++], 300, "PATH=/usr/local/bin:/usr/local/sbin:/usr/bin:/usr/sbin:/bin:/sbin");
    snprintf(env[ne++], 300, "LANG=en_US.UTF-8");
    snprintf(env[ne++], 300, "LC_CTYPE=en_US.UTF-8");
    snprintf(env[ne++], 300, "TERM_PROGRAM=OpenTerminal");
    char *envp[11];
    for (int i = 0; i < ne; i++) envp[i] = env[i];
    envp[ne] = NULL;
    struct winsize ws = { (unsigned short)sp->rows, (unsigned short)sp->cols, 0, 0 };
    int max_fd = getdtablesize();
    if (max_fd < 0 || max_fd > 4096) max_fd = 4096;

    what = "fork";
    s->pid = fork();
    if (s->pid == 0) child(tty, max_fd, shells, argv0s, envp, home, &ws);
    if (s->pid < 0) goto fail;

    pthread_mutex_init(&s->lock, NULL);
    pthread_attr_t at;
    pthread_attr_init(&at);
    pthread_attr_setdetachstate(&at, PTHREAD_CREATE_DETACHED);
    pthread_attr_setstacksize(&at, 64 * 1024);
    pthread_t th;
    count(1);
    int rc = pthread_create(&th, &at, reader, s);
    pthread_attr_destroy(&at);
    if (rc) {
        count(-1);
        kill(s->pid, SIGKILL);
        waitpid(s->pid, NULL, 0);
        pthread_mutex_destroy(&s->lock);
        what = "thread";
        errno = rc;
        goto fail;
    }
    return s;
fail:
    if (err && errlen) snprintf(err, errlen, "%s: %s", what, strerror(errno));
    if (s) {
        if (s->fd >= 0) close(s->fd);
        if (s->wake_pipe[0] >= 0) close(s->wake_pipe[0]);
        if (s->wake_pipe[1] >= 0) close(s->wake_pipe[1]);
        free(s);
    }
    return NULL;
}

size_t ot_session_read(ot_session *s, char *buf, size_t cap)
{
    pthread_mutex_lock(&s->lock);
    int was_full = s->len == OT_RING_SIZE;
    size_t n = s->len < cap ? s->len : cap;
    size_t first = n < OT_RING_SIZE - s->head ? n : OT_RING_SIZE - s->head;
    memcpy(buf, s->ring + s->head, first);
    memcpy(buf + first, s->ring, n - first);
    s->head = (s->head + n) % OT_RING_SIZE;
    s->len -= n;
    if (!s->len) s->notified = 0;
    pthread_mutex_unlock(&s->lock);
    if (was_full && n) poke(s);
    return n;
}

int ot_session_write(ot_session *s, const char *data, size_t len)
{
    pthread_mutex_lock(&s->lock);
    int ok = !s->eof && s->in_len + len <= OT_INPUT_MAX;
    // Ctrl-C: l'arretrato non ancora mostrato si butta, così l'interruzione si vede subito anche su un 3GS.
    // Solo se il terminale lo tratta come interruzione (non nei programmi a tutto schermo che leggono i tasti).
    struct termios tio;
    if (ok && len && memchr(data, 3, len) && tcgetattr(s->fd, &tio) == 0 && (tio.c_lflag & ISIG) &&
        !(tio.c_lflag & NOFLSH) && tio.c_cc[VINTR] == 3 && s->len) {
        s->head = 0;
        s->len = 1;
        s->ring[0] = 0x18;   // CAN: chiude una sequenza rimasta a metà
        poke(s);
    }
    if (ok && !s->in_len) {   // via diretta, se il pty accetta
        ssize_t n = write(s->fd, data, len > 512 ? 512 : len);
        if (n > 0) { data += n; len -= (size_t)n; }
    }
    if (ok && len) {
        if (s->in_len + len > s->in_cap) {
            size_t cap = (s->in_len + len) * 2;
            char *p = realloc(s->in, cap);
            if (p) { s->in = p; s->in_cap = cap; } else ok = 0;
        }
        if (ok) {
            memcpy(s->in + s->in_len, data, len);
            s->in_len += len;
        }
    }
    pthread_mutex_unlock(&s->lock);
    if (ok && len) poke(s);
    return ok;
}

void ot_session_resize(ot_session *s, int rows, int cols)
{
    struct winsize ws = { (unsigned short)rows, (unsigned short)cols, 0, 0 };
    pthread_mutex_lock(&s->lock);
    ioctl(s->fd, TIOCSWINSZ, &ws);   // il kernel manda SIGWINCH
    pthread_mutex_unlock(&s->lock);
}

int ot_session_finished(ot_session *s, int *status)
{
    pthread_mutex_lock(&s->lock);
    int done = s->eof && !s->len;
    if (done && status) *status = s->status;
    pthread_mutex_unlock(&s->lock);
    return done;
}

pid_t ot_session_pid(ot_session *s) { return s->pid; }

void ot_session_close(ot_session *s)
{
    pthread_mutex_lock(&s->lock);
    s->closing = 1;
    poke(s);                        // sotto il blocco: il thread non può liberare s prima dell'unlock
    pthread_mutex_unlock(&s->lock);
}
