// SPDX-License-Identifier: GPL-3.0-or-later
// Motore e traduzione dei tasti: sequenze, UTF-8 spezzato, ridimensionamenti, storia limitata.
#include "ot_term.h"
#include "check.h"

static char out[8192];
static size_t out_len;
static int bells;
static char title[256];
static void on_out(void *c, const char *s, size_t n) { if (out_len + n < sizeof out) { memcpy(out + out_len, s, n); out_len += n; out[out_len] = 0; } }
static void on_bell(void *c) { bells++; }
static void on_title(void *c, const char *s) { snprintf(title, sizeof title, "%s", s); }
static const ot_callbacks cbs = { on_out, on_bell, on_title };

static void feed(ot_term *t, const char *s) { ot_term_write(t, s, strlen(s)); }
static ot_cell cell(ot_term *t, int row, int col)
{
    ot_cell l[OT_MAX_COLS];
    ot_term_get_line(t, ot_term_history(t) + row, l, ot_term_cols(t));
    return l[col];
}
static const char *line(ot_term *t, int l)
{
    static char b[4096];
    char *s = ot_term_copy(t, l, 0, l, ot_term_cols(t) - 1);
    snprintf(b, sizeof b, "%s", s);
    free(s);
    return b;
}
static const char *screen(ot_term *t, int row) { return line(t, ot_term_history(t) + row); }
static int sent(const char *want) { int ok = !strcmp(out, want); out_len = 0; out[0] = 0; return ok; }
static void clear_out(void) { out_len = 0; out[0] = 0; }

int main(void)
{
    ot_term *t = ot_term_new(5, 20, 50, &cbs, NULL);
    int r, c, v;

    feed(t, "hello\r\nworld");
    CHECK(!strcmp(screen(t, 0), "hello") && !strcmp(screen(t, 1), "world"));
    ot_term_cursor(t, &r, &c, &v);
    CHECK(r == 1 && c == 5 && v);
    feed(t, "\033[2J\033[H\033[1;4;7;9mA\033[0m\033[31mB\033[38;5;200mC\033[48;2;10;20;30mD\033[0m\033[95;103mE");
    CHECK(cell(t, 0, 0).attr == (OT_BOLD | OT_UNDERLINE | OT_REVERSE | OT_STRIKE));
    CHECK(cell(t, 0, 1).fg == (OT_INDEXED | 1) && !cell(t, 0, 1).attr);
    CHECK(cell(t, 0, 2).fg == (OT_INDEXED | 200));
    CHECK(cell(t, 0, 3).bg == (OT_RGB | 0x0A141E));
    CHECK(cell(t, 0, 4).fg == (OT_INDEXED | 13) && cell(t, 0, 4).bg == (OT_INDEXED | 11));
    feed(t, "\033[0m\033[?25l");
    ot_term_cursor(t, &r, &c, &v);
    CHECK(!v);
    feed(t, "\033[?25h");

    // UTF-8 un byte alla volta, caratteri larghi e combinanti
    feed(t, "\033[2J\033[H");
    const char *u = "è€𝄞 中e\xcc\x81";
    for (const char *p = u; *p; p++) ot_term_write(t, p, 1);
    CHECK(cell(t, 0, 0).ch == 0xE8 && cell(t, 0, 1).ch == 0x20AC && cell(t, 0, 2).ch == 0x1D11E);
    CHECK(cell(t, 0, 4).ch == 0x4E2D && cell(t, 0, 4).width == 2 && cell(t, 0, 5).width == 0);
    CHECK(cell(t, 0, 6).ch == 'e' && cell(t, 0, 6).comb == 0x301);
    CHECK(!strcmp(screen(t, 0), u));

    // schermo alternativo: la storia non cambia e il contenuto torna
    feed(t, "\033[2J\033[Hkeep");
    int h = ot_term_history(t);
    feed(t, "\033[?1049h\033[Halt\r\n\n\n\n\n\n\n\n\n");
    CHECK(ot_term_altscreen(t) && ot_term_history(t) == 0);
    feed(t, "\033[?1049l");
    CHECK(!ot_term_altscreen(t) && ot_term_history(t) == h && !strcmp(screen(t, 0), "keep"));

    // regione di scorrimento
    feed(t, "\033[2J\033[H1\r\n2\r\n3\r\n4\r\n5\033[2;4r\033[4;1H\nx\033[r");
    CHECK(!strcmp(screen(t, 0), "1") && !strcmp(screen(t, 1), "3") && !strcmp(screen(t, 3), "x") && !strcmp(screen(t, 4), "5"));

    // titolo, campanella, risposte
    feed(t, "\033]0;my ti");
    feed(t, "tle\007\a");
    CHECK(!strcmp(title, "my title") && bells == 1);
    clear_out();
    feed(t, "\033[2;3H\033[6n");
    CHECK(sent("\033[2;3R"));
    feed(t, "\033[c");
    CHECK(sent("\033[?1;2c"));

    // tasti: modalità cursore normale e applicazione, modificatori
    ot_term_key(t, OT_KEY_UP, 0); CHECK(sent("\033[A"));
    ot_term_key(t, OT_KEY_HOME, 0); CHECK(sent("\033[H"));
    feed(t, "\033[?1h");
    ot_term_key(t, OT_KEY_UP, 0); CHECK(sent("\033OA"));
    ot_term_key(t, OT_KEY_END, 0); CHECK(sent("\033OF"));
    ot_term_key(t, OT_KEY_LEFT, OT_MOD_CTRL); CHECK(sent("\033[1;5D"));
    feed(t, "\033[?1l");
    ot_term_key(t, OT_KEY_PGUP, 0); CHECK(sent("\033[5~"));
    ot_term_key(t, OT_KEY_PGDN, 0); CHECK(sent("\033[6~"));
    ot_term_key(t, OT_KEY_DEL, 0); CHECK(sent("\033[3~"));
    ot_term_key(t, OT_KEY_F1, 0); CHECK(sent("\033OP"));
    ot_term_key(t, OT_KEY_F1 + 4, 0); CHECK(sent("\033[15~"));
    ot_term_key(t, OT_KEY_F12, 0); CHECK(sent("\033[24~"));
    ot_term_key(t, OT_KEY_ENTER, 0); CHECK(sent("\r"));
    ot_term_key(t, OT_KEY_ESC, 0); CHECK(sent("\033"));
    ot_term_key(t, OT_KEY_BACKSPACE, 0); CHECK(sent("\177"));
    ot_term_key(t, OT_KEY_TAB, OT_MOD_SHIFT); CHECK(sent("\033[Z"));
    ot_term_text(t, 'c', OT_MOD_CTRL); CHECK(sent("\003"));
    ot_term_text(t, 'I', OT_MOD_CTRL); CHECK(sent("\t"));
    ot_term_text(t, '[', OT_MOD_CTRL); CHECK(sent("\033"));
    ot_term_text(t, ' ', OT_MOD_CTRL); CHECK(out_len == 1 && out[0] == 0); clear_out();
    ot_term_text(t, 'b', OT_MOD_ALT); CHECK(sent("\033b"));
    ot_term_text(t, 0xE8, 0); CHECK(sent("è"));
    ot_term_text(t, '\n', 0); CHECK(sent("\r"));

    // incolla: bracketed paste, niente ESC, a capo come Invio
    ot_term_paste(t, "a\r\nb\nc\033[201~d", 13); CHECK(sent("a\rb\rc[201~d"));
    feed(t, "\033[?2004h");
    ot_term_paste(t, "x\033[201~y", 8); CHECK(sent("\033[200~x[201~y\033[201~"));
    feed(t, "\033[?2004l");
    char big[3000]; memset(big, 'z', sizeof big);
    ot_term_paste(t, big, sizeof big); CHECK(out_len == 3000); clear_out();

    // mouse solo se richiesto
    ot_term_click(t, 0, 0); CHECK(out_len == 0 && !ot_term_mouse_mode(t));
    feed(t, "\033[?1000h\033[?1006h");
    CHECK(ot_term_mouse_mode(t));
    ot_term_click(t, 1, 2); CHECK(sent("\033[<0;3;2M\033[<0;3;2m"));
    feed(t, "\033[?1000l");
    ot_term_free(t);

    // storia limitata e identità delle righe
    t = ot_term_new(4, 10, 100, &cbs, NULL);
    for (int i = 0; i < 10000; i++) { char b[32]; snprintf(b, sizeof b, "n%d\r\n", i); feed(t, b); }
    CHECK(ot_term_history(t) == 100);
    CHECK(!strcmp(line(t, 0), "n9897") && !strcmp(line(t, 99), "n9996") && !strcmp(screen(t, 0), "n9997"));
    CHECK(ot_term_dropped(t) == 9997 - 100);
    size_t bytes = ot_term_history_bytes(t);
    CHECK(bytes > 0 && bytes < 100 * (16 + 10 * sizeof(ot_cell)));
    ot_term_set_scrollback(t, 10);
    CHECK(ot_term_history(t) == 10 && !strcmp(line(t, 0), "n9987"));
    feed(t, "\033[3J");
    CHECK(ot_term_history(t) == 0 && ot_term_history_bytes(t) == 0);
    ot_term_free(t);

    // righe andate a capo da sole: copiate senza interruzione, anche nella storia
    t = ot_term_new(3, 5, 20, &cbs, NULL);
    feed(t, "abcdefghij12\r\nz\r\n\r\n\r\n");
    char *s = ot_term_copy(t, 0, 0, ot_term_history(t) - 1, 4);
    CHECK(!strncmp(s, "abcdefghij12\nz", 14));
    free(s);
    ot_term_free(t);

    // ridimensionamento: le righe tornano dalla storia
    t = ot_term_new(10, 40, 100, &cbs, NULL);
    for (int i = 0; i < 30; i++) { char b[64]; snprintf(b, sizeof b, "\033[32mrow %d\033[0m\r\n", i); feed(t, b); }
    ot_term_resize(t, 4, 20);
    CHECK(ot_term_rows(t) == 4 && ot_term_cols(t) == 20 && !strcmp(screen(t, 2), "row 29"));
    ot_term_resize(t, 20, 80);
    CHECK(ot_term_history(t) == 11 && !strcmp(screen(t, 0), "row 11") && cell(t, 0, 0).fg == (OT_INDEXED | 2));
    ot_term_cursor(t, &r, &c, &v);
    CHECK(r == 19 && c == 0);
    ot_term_resize(t, 1, 2);
    ot_term_resize(t, 100000, 100000);
    CHECK(ot_term_rows(t) == OT_MAX_ROWS && ot_term_cols(t) == OT_MAX_COLS);
    ot_term_free(t);

    // regressioni di libvterm trovate col fuzz
    t = ot_term_new(3, 4, 5, &cbs, NULL);
    feed(t, "\033[5b");                       // REP senza carattere precedente: non deve bloccarsi
    feed(t, "\033[99999999999999999999C\033]999999999999999;x\007");
    feed(t, "abc中\r\n\033[1;1H中\033[9b");  // carattere largo sull'ultima colonna
    feed(t, "\033]0;ab\033");                 // stringa spezzata subito dopo ESC
    feed(t, "\\ok");
    feed(t, "\033P$q\xc3\xa8\033\\");
    CHECK(ot_term_rows(t) == 3);
    ot_term_free(t);

    t = ot_term_new(20, 20, 5, &cbs, NULL);
    feed(t, "\033[10;15r\033[18;18H\0337");  // regione e cursore salvato, poi schermo più piccolo
    ot_term_resize(t, 5, 8);
    feed(t, "\0338x\n\n\n\n\n\n\ny");
    CHECK(ot_term_rows(t) == 5);
    ot_term_free(t);

    // decodifica UTF-8
    uint32_t cp;
    CHECK(ot_utf8_decode("\xff", 1, &cp) == 1 && cp == 0xFFFD);
    CHECK(ot_utf8_decode("\xe2\x82", 2, &cp) == 1 && cp == 0xFFFD);
    return SUMMARY("engine");
}
