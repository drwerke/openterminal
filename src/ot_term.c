// SPDX-License-Identifier: GPL-3.0-or-later
#include "ot_term.h"
#include <stdlib.h>
#include <string.h>
#include "vterm.h"

typedef struct { uint16_t n; uint8_t wraps; ot_cell cells[]; } ot_line;

struct ot_term {
    VTerm *vt;
    VTermScreen *screen;
    VTermState *state;
    ot_callbacks cb;
    void *ctx;
    int rows, cols;
    ot_line **hist;          // anello di puntatori
    int cap, head, count;
    uint64_t dropped;
    size_t hist_bytes;
    int cur_row, cur_col, cur_visible, alt, mouse;
    char title[256];
    size_t title_len;
};

size_t ot_utf8_encode(uint32_t c, char *o)
{
    if (c > 0x10FFFF || (c >= 0xD800 && c < 0xE000)) c = 0xFFFD;
    if (c < 0x80) { o[0] = (char)c; return 1; }
    if (c < 0x800) { o[0] = (char)(0xC0 | c >> 6); o[1] = (char)(0x80 | (c & 63)); return 2; }
    if (c < 0x10000) {
        o[0] = (char)(0xE0 | c >> 12); o[1] = (char)(0x80 | (c >> 6 & 63)); o[2] = (char)(0x80 | (c & 63)); return 3;
    }
    o[0] = (char)(0xF0 | c >> 18); o[1] = (char)(0x80 | (c >> 12 & 63));
    o[2] = (char)(0x80 | (c >> 6 & 63)); o[3] = (char)(0x80 | (c & 63));
    return 4;
}

size_t ot_utf8_decode(const char *s, size_t len, uint32_t *cp)
{
    const unsigned char *p = (const unsigned char *)s;
    if (!len) { *cp = 0; return 0; }
    int n = p[0] < 0x80 ? 1 : (p[0] & 0xE0) == 0xC0 ? 2 : (p[0] & 0xF0) == 0xE0 ? 3 : (p[0] & 0xF8) == 0xF0 ? 4 : 0;
    if (!n || (size_t)n > len) { *cp = 0xFFFD; return 1; }
    uint32_t c = n == 1 ? p[0] : p[0] & (0x7F >> n);
    for (int i = 1; i < n; i++) {
        if ((p[i] & 0xC0) != 0x80) { *cp = 0xFFFD; return 1; }
        c = c << 6 | (p[i] & 0x3F);
    }
    *cp = c;
    return (size_t)n;
}

// ---- storia ----

static ot_line *hist_at(const ot_term *t, int i) { return t->hist[(t->head + i) % t->cap]; }

static size_t line_size(int n) { return sizeof(ot_line) + (size_t)n * sizeof(ot_cell); }

static void drop_oldest(ot_term *t)
{
    ot_line *l = t->hist[t->head];
    t->hist_bytes -= line_size(l->n);
    free(l);
    t->head = (t->head + 1) % t->cap;
    t->count--;
    t->dropped++;
}

void ot_term_clear_history(ot_term *t) { while (t->count) drop_oldest(t); }

void ot_term_set_scrollback(ot_term *t, int lines)
{
    if (lines < 0) lines = 0;
    if (lines > 100000) lines = 100000;
    while (t->count > lines) drop_oldest(t);
    ot_line **h = lines ? calloc((size_t)lines, sizeof *h) : NULL;
    if (lines && !h) return;
    for (int i = 0; i < t->count; i++) h[i] = hist_at(t, i);
    free(t->hist);
    t->hist = h;
    t->cap = lines;
    t->head = 0;
}

static uint32_t color_of(const VTermColor *c)
{
    if (VTERM_COLOR_IS_DEFAULT_FG(c) || VTERM_COLOR_IS_DEFAULT_BG(c)) return 0;
    if (VTERM_COLOR_IS_INDEXED(c)) return OT_INDEXED | c->indexed.idx;
    return OT_RGB | (uint32_t)c->rgb.red << 16 | (uint32_t)c->rgb.green << 8 | c->rgb.blue;
}

static void cell_from(ot_cell *o, const VTermScreenCell *c)
{
    memset(o, 0, sizeof *o);
    if (c->chars[0] != (uint32_t)-1) {
        o->ch = c->chars[0];
        o->comb = o->ch ? c->chars[1] : 0;
        o->width = (uint8_t)(c->width > 1 ? 2 : 1);
    }
    o->fg = color_of(&c->fg);
    o->bg = color_of(&c->bg);
    o->attr = (uint8_t)((c->attrs.bold ? OT_BOLD : 0) | (c->attrs.underline ? OT_UNDERLINE : 0) |
                        (c->attrs.reverse ? OT_REVERSE : 0) | (c->attrs.strike ? OT_STRIKE : 0) |
                        (c->attrs.conceal ? OT_CONCEAL : 0) | (c->attrs.italic ? OT_ITALIC : 0));
}

static int blank(const ot_cell *c) { return (!c->ch || c->ch == ' ') && !c->bg && !c->attr && c->width; }

static int sb_push(int cols, const VTermScreenCell *cells, void *user)
{
    ot_term *t = user;
    if (!t->cap) { t->dropped++; return 1; }
    ot_cell tmp[OT_MAX_COLS];
    if (cols > OT_MAX_COLS) cols = OT_MAX_COLS;
    int n = 0;
    for (int i = 0; i < cols; i++) {
        cell_from(&tmp[i], &cells[i]);
        if (!blank(&tmp[i])) n = i + 1;
    }
    // libvterm sposta le informazioni di riga prima di consegnare la riga: la riga 0 di adesso è quella che
    // seguiva la riga consegnata (scorrimento di una riga, il caso normale)
    int wraps = vterm_state_get_lineinfo(t->state, 0)->continuation;
    if (wraps) n = cols;
    ot_line *l = malloc(line_size(n));
    if (!l) return 0;
    l->n = (uint16_t)n;
    l->wraps = (uint8_t)wraps;
    memcpy(l->cells, tmp, (size_t)n * sizeof(ot_cell));
    if (t->count == t->cap) drop_oldest(t);
    t->hist[(t->head + t->count) % t->cap] = l;
    t->count++;
    t->hist_bytes += line_size(n);
    return 1;
}

static void to_color(uint32_t v, VTermColor *c, const VTermColor *def)
{
    if (!v) *c = *def;
    else if (v & OT_INDEXED) vterm_color_indexed(c, v & 255);
    else vterm_color_rgb(c, v >> 16 & 255, v >> 8 & 255, v & 255);
}

static int sb_pop(int cols, VTermScreenCell *cells, void *user)
{
    ot_term *t = user;
    if (!t->count) return 0;
    ot_line *l = hist_at(t, t->count - 1);
    VTermColor dfg, dbg;
    vterm_state_get_default_colors(t->state, &dfg, &dbg);
    for (int i = 0; i < cols; i++) {
        VTermScreenCell *c = &cells[i];
        memset(c, 0, sizeof *c);
        c->width = 1;
        c->fg = dfg;
        c->bg = dbg;
        if (i >= l->n) continue;
        const ot_cell *s = &l->cells[i];
        if (!s->width) continue;
        c->chars[0] = s->ch;
        c->chars[1] = s->comb;
        c->width = (char)(s->width == 2 && i + 1 < cols ? 2 : 1);
        to_color(s->fg, &c->fg, &dfg);
        to_color(s->bg, &c->bg, &dbg);
        c->attrs.bold = !!(s->attr & OT_BOLD);
        c->attrs.underline = !!(s->attr & OT_UNDERLINE);
        c->attrs.reverse = !!(s->attr & OT_REVERSE);
        c->attrs.strike = !!(s->attr & OT_STRIKE);
        c->attrs.conceal = !!(s->attr & OT_CONCEAL);
        c->attrs.italic = !!(s->attr & OT_ITALIC);
    }
    t->hist_bytes -= line_size(l->n);
    free(l);
    t->count--;
    return 1;
}

static int sb_clear(void *user) { ot_term_clear_history(user); return 1; }

// ---- proprietà ----

static int set_prop(VTermProp prop, VTermValue *v, void *user)
{
    ot_term *t = user;
    switch (prop) {
    case VTERM_PROP_CURSORVISIBLE: t->cur_visible = v->boolean; break;
    case VTERM_PROP_ALTSCREEN: t->alt = v->boolean; break;
    case VTERM_PROP_MOUSE: t->mouse = v->number; break;
    case VTERM_PROP_TITLE:
        if (v->string.initial) t->title_len = 0;
        for (size_t i = 0; i < v->string.len && t->title_len < sizeof t->title - 1; i++) {
            unsigned char c = (unsigned char)v->string.str[i];
            if (c >= 32 && c != 127) t->title[t->title_len++] = (char)c;
        }
        if (v->string.final) {
            t->title[t->title_len] = 0;
            if (t->cb.title) t->cb.title(t->ctx, t->title);
        }
        break;
    default: break;
    }
    return 1;
}

static int move_cursor(VTermPos pos, VTermPos old, int visible, void *user)
{
    ot_term *t = user;
    (void)old;
    t->cur_row = pos.row;
    t->cur_col = pos.col;
    t->cur_visible = visible;
    return 1;
}

static int ring(void *user)
{
    ot_term *t = user;
    if (t->cb.bell) t->cb.bell(t->ctx);
    return 1;
}

static void out_cb(const char *s, size_t len, void *user)
{
    ot_term *t = user;
    if (t->cb.output && len) t->cb.output(t->ctx, s, len);
}

static const VTermScreenCallbacks screen_cbs = {
    .movecursor = move_cursor, .settermprop = set_prop, .bell = ring,
    .sb_pushline = sb_push, .sb_popline = sb_pop, .sb_clear = sb_clear,
};

static int clamp(int v, int lo, int hi) { return v < lo ? lo : v > hi ? hi : v; }

ot_term *ot_term_new(int rows, int cols, int scrollback, const ot_callbacks *cb, void *ctx)
{
    ot_term *t = calloc(1, sizeof *t);
    if (!t) return NULL;
    t->rows = clamp(rows, 1, OT_MAX_ROWS);
    t->cols = clamp(cols, 2, OT_MAX_COLS);
    if (cb) t->cb = *cb;
    t->ctx = ctx;
    t->cur_visible = 1;
    t->vt = vterm_new(t->rows, t->cols);
    if (!t->vt) { free(t); return NULL; }
    vterm_set_utf8(t->vt, 1);
    vterm_output_set_callback(t->vt, out_cb, t);
    t->state = vterm_obtain_state(t->vt);
    t->screen = vterm_obtain_screen(t->vt);
    vterm_screen_set_callbacks(t->screen, &screen_cbs, t);
    vterm_screen_enable_altscreen(t->screen, 1);
    ot_term_set_scrollback(t, scrollback);
    vterm_screen_reset(t->screen, 1);
    return t;
}

void ot_term_free(ot_term *t)
{
    if (!t) return;
    ot_term_clear_history(t);
    free(t->hist);
    vterm_free(t->vt);
    free(t);
}

void ot_term_write(ot_term *t, const char *bytes, size_t len) { vterm_input_write(t->vt, bytes, len); }

void ot_term_resize(ot_term *t, int rows, int cols)
{
    rows = clamp(rows, 1, OT_MAX_ROWS);
    cols = clamp(cols, 2, OT_MAX_COLS);
    if (rows == t->rows && cols == t->cols) return;
    t->rows = rows;
    t->cols = cols;
    vterm_set_size(t->vt, rows, cols);
    VTermPos p;
    vterm_state_get_cursorpos(t->state, &p);
    t->cur_row = clamp(p.row, 0, rows - 1);
    t->cur_col = clamp(p.col, 0, cols - 1);
}

int ot_term_rows(const ot_term *t) { return t->rows; }
int ot_term_cols(const ot_term *t) { return t->cols; }
int ot_term_history(const ot_term *t) { return t->alt ? 0 : t->count; }
uint64_t ot_term_dropped(const ot_term *t) { return t->dropped; }
size_t ot_term_history_bytes(const ot_term *t) { return t->hist_bytes; }
int ot_term_altscreen(const ot_term *t) { return t->alt; }
int ot_term_mouse_mode(const ot_term *t) { return t->mouse; }

void ot_term_cursor(const ot_term *t, int *row, int *col, int *visible)
{
    *row = clamp(t->cur_row, 0, t->rows - 1);
    *col = clamp(t->cur_col, 0, t->cols - 1);
    *visible = t->cur_visible;
}

void ot_term_get_line(const ot_term *t, int line, ot_cell *out, int cols)
{
    int h = ot_term_history(t);
    memset(out, 0, (size_t)cols * sizeof *out);
    for (int i = 0; i < cols; i++) out[i].width = 1;
    if (line < 0) return;
    if (line < h) {
        const ot_line *l = hist_at(t, line);
        int n = l->n < cols ? l->n : cols;
        memcpy(out, l->cells, (size_t)n * sizeof *out);
        return;
    }
    VTermPos pos = { .row = line - h };
    if (pos.row >= t->rows) return;
    for (pos.col = 0; pos.col < cols && pos.col < t->cols; pos.col++) {
        VTermScreenCell c;
        if (!vterm_screen_get_cell(t->screen, pos, &c)) continue;
        cell_from(&out[pos.col], &c);
        if (out[pos.col].width == 2 && pos.col + 1 < cols) {
            ot_cell *next = &out[pos.col + 1];
            *next = out[pos.col];
            next->ch = next->comb = 0;
            next->width = 0;
            pos.col++;
        }
    }
}

int ot_term_line_wraps(const ot_term *t, int line)
{
    int h = ot_term_history(t);
    if (line < 0) return 0;
    if (line < h) return hist_at(t, line)->wraps;
    int row = line - h + 1;
    return row < t->rows ? vterm_state_get_lineinfo(t->state, row)->continuation : 0;
}

char *ot_term_copy(const ot_term *t, int line0, int col0, int line1, int col1)
{
    int total = ot_term_history(t) + t->rows;
    if (line0 > line1 || (line0 == line1 && col0 > col1)) {
        int l = line0, c = col0;
        line0 = line1; col0 = col1; line1 = l; col1 = c;
    }
    line0 = clamp(line0, 0, total - 1);
    line1 = clamp(line1, 0, total - 1);
    size_t cap = 256, len = 0;
    char *s = malloc(cap);
    ot_cell row[OT_MAX_COLS];
    for (int line = line0; s && line <= line1; line++) {
        // le righe di storia possono essere più larghe dello schermo attuale
        int width = t->cols;
        if (line < ot_term_history(t) && hist_at(t, line)->n > width) width = hist_at(t, line)->n;
        ot_term_get_line(t, line, row, width);
        int a = line == line0 ? clamp(col0, 0, width) : 0;
        int b = line == line1 ? clamp(col1 + 1, 0, width) : width;
        int wraps = ot_term_line_wraps(t, line);
        if (b == width && !wraps)
            while (b > a && blank(&row[b - 1])) b--;
        if (len + (size_t)width * 8 + 2 > cap) {
            cap = (len + (size_t)width * 8 + 2) * 2;
            char *n = realloc(s, cap);
            if (!n) { free(s); return NULL; }
            s = n;
        }
        for (int i = a; i < b; i++) {
            if (!row[i].width) continue;
            len += ot_utf8_encode(row[i].ch ? row[i].ch : ' ', s + len);
            if (row[i].comb) len += ot_utf8_encode(row[i].comb, s + len);
        }
        if (line < line1 && !wraps) s[len++] = '\n';
    }
    if (s) s[len] = 0;
    return s;
}

// ---- ingresso ----

void ot_term_text(ot_term *t, uint32_t c, int mods)
{
    if (c == '\n' || c == '\r') { ot_term_key(t, OT_KEY_ENTER, mods); return; }
    if (c == '\t') { ot_term_key(t, OT_KEY_TAB, mods); return; }
    if (mods & OT_MOD_CTRL) {
        if (c >= 'a' && c <= 'z') c -= 'a' - 1;
        else if (c >= '@' && c <= '_') c &= 0x1F;
        else if (c == ' ' || c == '2') c = 0;
        else if (c >= '3' && c <= '7') c = c - '3' + 27;
        else if (c == '8' || c == '?') c = 127;
        else if (c == '/' || c == '-') c = 31;
    }
    char b[8];
    size_t n = 0;
    if (mods & OT_MOD_ALT) b[n++] = 27;
    n += ot_utf8_encode(c, b + n);
    out_cb(b, n, t);
}

void ot_term_key(ot_term *t, ot_key key, int mods)
{
    const char *lit = NULL;
    if (key == OT_KEY_ENTER) lit = "\r";
    else if (key == OT_KEY_ESC) lit = "\033";
    else if (key == OT_KEY_TAB) lit = mods & OT_MOD_SHIFT ? "\033[Z" : "\t";
    else if (key == OT_KEY_BACKSPACE) lit = mods & OT_MOD_CTRL ? "\b" : "\177";
    if (lit) {
        if (mods & OT_MOD_ALT) out_cb("\033", 1, t);
        out_cb(lit, strlen(lit), t);
        return;
    }
    static const VTermKey map[] = {
        [OT_KEY_UP] = VTERM_KEY_UP, [OT_KEY_DOWN] = VTERM_KEY_DOWN, [OT_KEY_LEFT] = VTERM_KEY_LEFT,
        [OT_KEY_RIGHT] = VTERM_KEY_RIGHT, [OT_KEY_INS] = VTERM_KEY_INS, [OT_KEY_DEL] = VTERM_KEY_DEL,
        [OT_KEY_HOME] = VTERM_KEY_HOME, [OT_KEY_END] = VTERM_KEY_END, [OT_KEY_PGUP] = VTERM_KEY_PAGEUP,
        [OT_KEY_PGDN] = VTERM_KEY_PAGEDOWN,
    };
    VTermModifier m = (VTermModifier)((mods & OT_MOD_SHIFT ? VTERM_MOD_SHIFT : 0) |
                                      (mods & OT_MOD_ALT ? VTERM_MOD_ALT : 0) | (mods & OT_MOD_CTRL ? VTERM_MOD_CTRL : 0));
    if (key >= OT_KEY_F1 && key <= OT_KEY_F12) vterm_keyboard_key(t->vt, VTERM_KEY_FUNCTION(key - OT_KEY_F1 + 1), m);
    else if (key >= OT_KEY_UP && key <= OT_KEY_PGDN) vterm_keyboard_key(t->vt, map[key], m);
}

void ot_term_paste(ot_term *t, const char *s, size_t len)
{
    char buf[512];
    size_t n = 0;
    vterm_keyboard_start_paste(t->vt);
    for (size_t i = 0; i < len; ) {
        uint32_t c;
        i += ot_utf8_decode(s + i, len - i, &c);
        if (c == '\n') { if (i >= 2 && s[i - 2] == '\r') continue; c = '\r'; }
        // niente comandi di controllo (in particolare ESC): il testo non può chiudere la modalità incolla
        if ((c < 32 && c != '\r' && c != '\t') || (c >= 127 && c < 160)) continue;
        n += ot_utf8_encode(c, buf + n);
        if (n > sizeof buf - 8) { out_cb(buf, n, t); n = 0; }
    }
    out_cb(buf, n, t);
    vterm_keyboard_end_paste(t->vt);
}

void ot_term_click(ot_term *t, int row, int col)
{
    if (!t->mouse) return;
    vterm_mouse_move(t->vt, row, col, VTERM_MOD_NONE);
    vterm_mouse_button(t->vt, 1, true, VTERM_MOD_NONE);
    vterm_mouse_button(t->vt, 1, false, VTERM_MOD_NONE);
}
