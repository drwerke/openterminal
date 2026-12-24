// SPDX-License-Identifier: GPL-3.0-or-later
// Motore del terminale: involucro di libvterm con scorrimento indietro limitato. Nessuna dipendenza da UIKit.
#ifndef OT_TERM_H
#define OT_TERM_H
#include <stddef.h>
#include <stdint.h>

typedef struct ot_term ot_term;

// colori: 0 = predefinito; OT_INDEXED | indice; OT_RGB | 0xRRGGBB
#define OT_INDEXED 0x01000000u
#define OT_RGB 0x02000000u

enum { OT_BOLD = 1, OT_UNDERLINE = 2, OT_REVERSE = 4, OT_STRIKE = 8, OT_CONCEAL = 16, OT_ITALIC = 32 };
enum { OT_MOD_SHIFT = 1, OT_MOD_ALT = 2, OT_MOD_CTRL = 4 };
typedef enum {
    OT_KEY_ENTER = 1, OT_KEY_TAB, OT_KEY_BACKSPACE, OT_KEY_ESC, OT_KEY_UP, OT_KEY_DOWN, OT_KEY_LEFT, OT_KEY_RIGHT,
    OT_KEY_INS, OT_KEY_DEL, OT_KEY_HOME, OT_KEY_END, OT_KEY_PGUP, OT_KEY_PGDN,
    OT_KEY_F1, OT_KEY_F12 = OT_KEY_F1 + 11
} ot_key;

// cella senza riempimento implicito: si può confrontare con memcmp. ch == 0: vuota
typedef struct {
    uint32_t ch, comb;
    uint32_t fg, bg;
    uint8_t attr, width;   // width 0: seconda metà di un carattere largo
    uint16_t zero;
} ot_cell;

typedef struct {
    void (*output)(void *ctx, const char *bytes, size_t len);  // risposte e tasti verso il pty
    void (*bell)(void *ctx);
    void (*title)(void *ctx, const char *title);
} ot_callbacks;

#define OT_MAX_ROWS 200
#define OT_MAX_COLS 500

ot_term *ot_term_new(int rows, int cols, int scrollback, const ot_callbacks *cb, void *ctx);
void ot_term_free(ot_term *t);
void ot_term_write(ot_term *t, const char *bytes, size_t len);
void ot_term_resize(ot_term *t, int rows, int cols);
int ot_term_rows(const ot_term *t);
int ot_term_cols(const ot_term *t);

int ot_term_history(const ot_term *t);              // righe di scorrimento indietro
void ot_term_set_scrollback(ot_term *t, int lines);
void ot_term_clear_history(ot_term *t);
uint64_t ot_term_dropped(const ot_term *t);         // righe scartate: identità stabile delle righe
size_t ot_term_history_bytes(const ot_term *t);
// riga 0..history-1 = storia, history..history+rows-1 = schermo. Riempie cols celle.
void ot_term_get_line(const ot_term *t, int line, ot_cell *out, int cols);
int ot_term_line_wraps(const ot_term *t, int line); // continua nella riga successiva
// testo UTF-8 tra due posizioni comprese; il chiamante libera con free()
char *ot_term_copy(const ot_term *t, int line0, int col0, int line1, int col1);

void ot_term_cursor(const ot_term *t, int *row, int *col, int *visible);
int ot_term_altscreen(const ot_term *t);
int ot_term_mouse_mode(const ot_term *t);           // 0 = il programma non vuole il mouse

void ot_term_text(ot_term *t, uint32_t codepoint, int mods);
void ot_term_key(ot_term *t, ot_key key, int mods);
void ot_term_paste(ot_term *t, const char *utf8, size_t len);
void ot_term_click(ot_term *t, int row, int col);

size_t ot_utf8_decode(const char *s, size_t len, uint32_t *cp);  // byte consumati (>0 se len>0)
size_t ot_utf8_encode(uint32_t cp, char *out);                  // out di almeno 4 byte
#endif
