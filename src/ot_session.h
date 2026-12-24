// SPDX-License-Identifier: GPL-3.0-or-later
// Shell su pty con un thread di lettura e contropressione. Nessuna dipendenza da UIKit.
#ifndef OT_SESSION_H
#define OT_SESSION_H
#include <stddef.h>
#include <sys/types.h>

typedef struct ot_session ot_session;

// chiamata dal thread di lettura, col blocco preso: deve solo segnalare (per esempio dispatch_async)
typedef void (*ot_wake_fn)(void *ctx);

#define OT_RING_SIZE (64 * 1024)     // output non ancora consumato: oltre, la shell aspetta
#define OT_INPUT_MAX (4 * 1024 * 1024)

typedef struct {
    const char *shell;   // NULL o "": quella dell'utente
    const char *term;    // NULL: scelto in base alla terminfo presente
    int rows, cols;
} ot_spawn;

const char *ot_default_term(void);
ot_session *ot_session_start(const ot_spawn *sp, ot_wake_fn wake, void *ctx, char *err, size_t errlen);
size_t ot_session_read(ot_session *s, char *buf, size_t cap);        // non blocca
int ot_session_write(ot_session *s, const char *data, size_t len);   // non blocca; 0 se la coda è piena
void ot_session_resize(ot_session *s, int rows, int cols);
int ot_session_finished(ot_session *s, int *status);                 // processo finito e output tutto letto
pid_t ot_session_pid(ot_session *s);
void ot_session_close(ot_session *s);                                // SIGHUP; s non è più valido
int ot_sessions_alive(void);                                         // thread ancora al lavoro
#endif
