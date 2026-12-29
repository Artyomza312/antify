// BiDi run-splitting wrapper around HarfBuzz's `hb_shape()` for Linux.
//
// `pkg/ui`'s `linux/text_linux.c` passes an entire line directly to `hb_shape()`
// after `hb_buffer_guess_segment_properties()`. On mixed Persian + English lines
// (e.g. "سلام از tame impala شماعی"), HarfBuzz treats the entire buffer as RTL
// and reverses English letters ("alapmi emat"). It also breaks caret alignment
// against `pkg/ui`'s own UAX #9 `bidi_offsets()`.
//
// This interposer leaves pure-LTR and pure-RTL buffers untouched (zero overhead)
// and splits mixed buffers into UAX #9 directional runs (P2/P3, W1-W7, N1-N2,
// I1-I2, L1-L2) shaped individually with the real `hb_shape`, then reassembled
// in visual left-to-right order while preserving original UTF-8 byte clusters.
#define _GNU_SOURCE

#if __has_include(<hb.h>) && defined(__linux__)

#include <dlfcn.h>
#include <hb.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef void (*hb_shape_fn)(hb_font_t *, hb_buffer_t *, const hb_feature_t *, unsigned int);

static _Atomic hb_shape_fn g_real_hb_shape = NULL;

static hb_shape_fn real_hb_shape(void) {
    hb_shape_fn fn = atomic_load(&g_real_hb_shape);
    if (!fn) {
        fn = (hb_shape_fn)dlsym(RTLD_NEXT, "hb_shape");
        if (fn && fn != hb_shape) {
            atomic_store(&g_real_hb_shape, fn);
        } else {
            return NULL;
        }
    }
    return fn;
}

// UAX #9 bidi classes.
enum {
    BC_L = 0,
    BC_R,
    BC_AL,
    BC_EN,
    BC_AN,
    BC_ES,
    BC_ET,
    BC_CS,
    BC_NSM,
    BC_BN,
    BC_WS,
    BC_ON
};

static uint8_t bidi_cls(uint32_t cp, hb_unicode_funcs_t *uf) {
    // Marks and joiners (ZWNJ, ZWJ, etc.)
    if (cp == 0x200Cu || cp == 0x200Du || cp == 0xFEFFu) return BC_BN;
    if (cp == 0x200Eu) return BC_L;   // LRM
    if (cp == 0x200Fu) return BC_R;   // RLM
    if (cp == 0x061Cu) return BC_AL;  // ALM

    // Whitespace
    if (cp == ' ' || cp == '\t' || cp == '\f' || cp == '\n' || cp == '\r' ||
        cp == 0x00A0u || cp == 0x1680u || (cp >= 0x2000u && cp <= 0x200Au) ||
        cp == 0x202Fu || cp == 0x205Fu || cp == 0x3000u) {
        return BC_WS;
    }

    // ASCII digits and separators
    if (cp >= '0' && cp <= '9') return BC_EN;
    if (cp == '+' || cp == '-') return BC_ES;
    if (cp == '#' || cp == '$' || cp == '%' || cp == 0x066Au || cp == 0x0609u || cp == 0x060Au) return BC_ET;
    if (cp == ',' || cp == '.' || cp == ':' || cp == '/' || cp == 0x060Cu || cp == 0x066Cu || cp == 0x066Bu) return BC_CS;

    // Extended Arabic-Indic (Persian) digits are EN in Unicode; Arabic-Indic digits are AN.
    if (cp >= 0x06F0u && cp <= 0x06F9u) return BC_EN;
    if (cp >= 0x0660u && cp <= 0x0669u) return BC_AN;

    // Combining / non-spacing marks
    hb_unicode_general_category_t gc = hb_unicode_general_category(uf, cp);
    if (gc == HB_UNICODE_GENERAL_CATEGORY_NON_SPACING_MARK ||
        gc == HB_UNICODE_GENERAL_CATEGORY_ENCLOSING_MARK) {
        return BC_NSM;
    }
    if (gc == HB_UNICODE_GENERAL_CATEGORY_FORMAT) {
        return BC_BN;
    }

    // Common neutral punctuation
    if ((cp >= 0x0021u && cp <= 0x002Fu) || (cp >= 0x003Au && cp <= 0x0040u) ||
        (cp >= 0x005Bu && cp <= 0x0060u) || (cp >= 0x007Bu && cp <= 0x007Eu) ||
        cp == 0x00ABu || cp == 0x00BBu || cp == 0x061Bu || cp == 0x061Fu ||
        cp == 0x06D4u || (cp >= 0x2010u && cp <= 0x2027u) ||
        (cp >= 0x2030u && cp <= 0x205Eu)) {
        return BC_ON;
    }

    // Strong Arabic/Persian blocks (AL)
    if ((cp >= 0x0600u && cp <= 0x06FFu) ||
        (cp >= 0x0750u && cp <= 0x077Fu) ||
        (cp >= 0x0870u && cp <= 0x08FFu) ||
        (cp >= 0xFB50u && cp <= 0xFDFFu) ||
        (cp >= 0xFE70u && cp <= 0xFEFCu) ||
        (cp >= 0x1EE00u && cp <= 0x1EEFFu)) {
        if (gc == HB_UNICODE_GENERAL_CATEGORY_OTHER_PUNCTUATION ||
            gc == HB_UNICODE_GENERAL_CATEGORY_CURRENCY_SYMBOL ||
            gc == HB_UNICODE_GENERAL_CATEGORY_OPEN_PUNCTUATION ||
            gc == HB_UNICODE_GENERAL_CATEGORY_CLOSE_PUNCTUATION) {
            return BC_ON;
        }
        return BC_AL;
    }

    // Strong Hebrew and other RTL blocks (R)
    if ((cp >= 0x0590u && cp <= 0x05FFu) ||
        (cp >= 0x0700u && cp <= 0x074Fu) ||
        (cp >= 0x0780u && cp <= 0x07BFu) ||
        (cp >= 0x07C0u && cp <= 0x07FFu) ||
        (cp >= 0x0800u && cp <= 0x086Fu) ||
        (cp >= 0xFB1Du && cp <= 0xFB4Fu)) {
        return BC_R;
    }

    // Remaining letters default to LTR; symbols/punctuation default to ON.
    if (gc == HB_UNICODE_GENERAL_CATEGORY_UPPERCASE_LETTER ||
        gc == HB_UNICODE_GENERAL_CATEGORY_LOWERCASE_LETTER ||
        gc == HB_UNICODE_GENERAL_CATEGORY_TITLECASE_LETTER ||
        gc == HB_UNICODE_GENERAL_CATEGORY_MODIFIER_LETTER ||
        gc == HB_UNICODE_GENERAL_CATEGORY_OTHER_LETTER) {
        return BC_L;
    }
    return BC_ON;
}

typedef struct {
    uint32_t lo;
    uint32_t hi;
    uint8_t  level;
} BidiRun;

static bool is_strong_r(uint8_t c) { return c == BC_R || c == BC_EN || c == BC_AN; }

static uint8_t resolve_bidi_levels(const uint8_t *orig_cls, uint8_t *cls, uint8_t *lvl, uint32_t n) {
    // P2/P3: paragraph base level from first strong character.
    uint8_t base = 0;
    for (uint32_t i = 0; i < n; i++) {
        if (orig_cls[i] == BC_L) { base = 0; break; }
        if (orig_cls[i] == BC_R || orig_cls[i] == BC_AL) { base = 1; break; }
    }
    uint8_t sos = base ? BC_R : BC_L;
    uint8_t eos = sos;

    memcpy(cls, orig_cls, n);

    // W1: NSM takes previous class (or sos).
    uint8_t prev = sos;
    for (uint32_t i = 0; i < n; i++) {
        if (cls[i] == BC_BN) continue;
        if (cls[i] == BC_NSM) {
            cls[i] = prev;
        } else {
            prev = cls[i];
        }
    }

    // W2: EN preceded by strong AL becomes AN.
    uint8_t strong = sos;
    for (uint32_t i = 0; i < n; i++) {
        uint8_t c = cls[i];
        if (c == BC_L || c == BC_R || c == BC_AL) {
            strong = c;
        } else if (c == BC_EN && strong == BC_AL) {
            cls[i] = BC_AN;
        }
    }

    // W3: AL -> R.
    for (uint32_t i = 0; i < n; i++) {
        if (cls[i] == BC_AL) cls[i] = BC_R;
    }

    // W4: single ES/CS between matching numbers.
    for (uint32_t i = 1; i + 1 < n; i++) {
        if (cls[i] == BC_ES || cls[i] == BC_CS) {
            uint32_t p = i;
            while (p > 0 && cls[p - 1] == BC_BN) p--;
            uint32_t q = i + 1;
            while (q < n && cls[q] == BC_BN) q++;
            if (p > 0 && q < n) {
                uint8_t pc = cls[p - 1], nc = cls[q];
                if (cls[i] == BC_ES && pc == BC_EN && nc == BC_EN) cls[i] = BC_EN;
                else if (cls[i] == BC_CS && pc == BC_EN && nc == BC_EN) cls[i] = BC_EN;
                else if (cls[i] == BC_CS && pc == BC_AN && nc == BC_AN) cls[i] = BC_AN;
            }
        }
    }

    // W5: ET sequences adjacent to EN become EN.
    for (uint32_t i = 0; i < n; i++) {
        if (cls[i] != BC_ET) continue;
        uint32_t j = i;
        while (j < n && (cls[j] == BC_ET || cls[j] == BC_BN)) j++;
        uint32_t p = i;
        while (p > 0 && cls[p - 1] == BC_BN) p--;
        bool adj_en = (p > 0 && cls[p - 1] == BC_EN) || (j < n && cls[j] == BC_EN);
        if (adj_en) {
            for (uint32_t k = i; k < j; k++) {
                if (cls[k] == BC_ET) cls[k] = BC_EN;
            }
        }
        i = j > i ? j - 1 : i;
    }

    // W6: remaining ES/ET/CS -> ON.
    for (uint32_t i = 0; i < n; i++) {
        if (cls[i] == BC_ES || cls[i] == BC_ET || cls[i] == BC_CS) cls[i] = BC_ON;
    }

    // W7: EN preceded by strong L becomes L.
    strong = sos;
    for (uint32_t i = 0; i < n; i++) {
        uint8_t c = cls[i];
        if (c == BC_L || c == BC_R) {
            strong = c;
        } else if (c == BC_EN && strong == BC_L) {
            cls[i] = BC_L;
        }
    }

    // N1/N2: resolve neutrals (WS, ON, BN).
    for (uint32_t i = 0; i < n; i++) {
        if (cls[i] != BC_ON && cls[i] != BC_WS && cls[i] != BC_BN) continue;
        uint32_t j = i;
        while (j < n && (cls[j] == BC_ON || cls[j] == BC_WS || cls[j] == BC_BN)) j++;
        uint8_t lc = (i > 0) ? cls[i - 1] : sos;
        uint8_t rc = (j < n) ? cls[j] : eos;
        uint8_t l_dir = is_strong_r(lc) ? BC_R : BC_L;
        uint8_t r_dir = is_strong_r(rc) ? BC_R : BC_L;
        uint8_t fill = (l_dir == r_dir) ? l_dir : sos;
        for (uint32_t k = i; k < j; k++) {
            cls[k] = fill;
        }
        i = j > i ? j - 1 : i;
    }

    // I1/I2: implicit embedding levels.
    for (uint32_t i = 0; i < n; i++) {
        uint8_t c = cls[i];
        if (base == 0) {
            if (c == BC_R) lvl[i] = 1;
            else if (c == BC_EN || c == BC_AN) lvl[i] = 2;
            else lvl[i] = 0;
        } else {
            if (c == BC_L || c == BC_EN || c == BC_AN) lvl[i] = 2;
            else lvl[i] = 1;
        }
    }

    // L1: trailing whitespace resets to paragraph base level.
    for (uint32_t i = n; i > 0; i--) {
        if (orig_cls[i - 1] == BC_WS || orig_cls[i - 1] == BC_BN) {
            lvl[i - 1] = base;
        } else {
            break;
        }
    }

    return base;
}

static void reverse_runs(BidiRun *runs, uint32_t lo, uint32_t hi) {
    while (lo < hi) {
        BidiRun tmp = runs[lo];
        runs[lo] = runs[hi];
        runs[hi] = tmp;
        lo++;
        hi--;
    }
}

void hb_shape(hb_font_t *font, hb_buffer_t *buf, const hb_feature_t *features, unsigned int num_features) {
    hb_shape_fn real_fn = real_hb_shape();
    if (!real_fn) return;
    if (!font || !buf) {
        real_fn(font, buf, features, num_features);
        return;
    }

    unsigned int count = 0;
    const hb_glyph_info_t *in_info = hb_buffer_get_glyph_infos(buf, &count);
    hb_direction_t orig_dir = hb_buffer_get_direction(buf);
    if (!in_info || count <= 1u || HB_DIRECTION_IS_VERTICAL(orig_dir) ||
        hb_buffer_get_content_type(buf) != HB_BUFFER_CONTENT_TYPE_UNICODE) {
        real_fn(font, buf, features, num_features);
        return;
    }

    // Zero-alloc pre-scan: pure ASCII (or no potential RTL/bidi controls) takes fast path directly.
    uint32_t n = (uint32_t)count;
    bool maybe_rtl = false;
    for (uint32_t i = 0; i < n; i++) {
        uint32_t cp = in_info[i].codepoint;
        if ((cp >= 0x0590u && cp <= 0x08FFu) || cp == 0x200Fu || cp == 0x061Cu ||
            (cp >= 0xFB1Du && cp <= 0xFDFFu) || (cp >= 0xFE70u && cp <= 0xFEFCu) ||
            (cp >= 0x10800u && cp <= 0x10FFFu) || (cp >= 0x1EE00u && cp <= 0x1EEFFu)) {
            maybe_rtl = true;
            break;
        }
    }
    if (!maybe_rtl) {
        real_fn(font, buf, features, num_features);
        return;
    }

    hb_codepoint_t st_cps[256];
    uint32_t st_cls_byte[256];
    uint8_t st_orig_cls[256], st_work_cls[256], st_lvl[256];
    bool use_heap = n > 256u;
    hb_codepoint_t *cps = use_heap ? malloc((size_t)n * sizeof(hb_codepoint_t)) : st_cps;
    uint32_t *cls_byte = use_heap ? malloc((size_t)n * sizeof(uint32_t)) : st_cls_byte;
    uint8_t *orig_cls = use_heap ? malloc((size_t)n) : st_orig_cls;
    uint8_t *work_cls = use_heap ? malloc((size_t)n) : st_work_cls;
    uint8_t *lvl = use_heap ? malloc((size_t)n) : st_lvl;
    if (!cps || !cls_byte || !orig_cls || !work_cls || !lvl) {
        if (use_heap) { free(cps); free(cls_byte); free(orig_cls); free(work_cls); free(lvl); }
        real_fn(font, buf, features, num_features);
        return;
    }

    hb_unicode_funcs_t *uf = hb_unicode_funcs_get_default();
    bool has_rtl = false, has_ltr = false, has_num = false;
    for (uint32_t i = 0; i < n; i++) {
        cps[i] = in_info[i].codepoint;
        cls_byte[i] = in_info[i].cluster;
        uint8_t c = bidi_cls(cps[i], uf);
        orig_cls[i] = c;
        if (c == BC_AL || c == BC_R) has_rtl = true;
        else if (c == BC_L) has_ltr = true;
        else if (c == BC_EN || c == BC_AN) has_num = true;
    }

    // Fast path: pure LTR or pure RTL with no numbers.
    if (!has_rtl || (!has_ltr && !has_num)) {
        if (use_heap) { free(cps); free(cls_byte); free(orig_cls); free(work_cls); free(lvl); }
        real_fn(font, buf, features, num_features);
        return;
    }

    uint8_t base = resolve_bidi_levels(orig_cls, work_cls, lvl, n);
    (void)base;

    // Coalesce into directional runs.
    BidiRun st_runs[256];
    BidiRun *runs = use_heap ? malloc((size_t)n * sizeof(BidiRun)) : st_runs;
    if (!runs) {
        if (use_heap) { free(cps); free(cls_byte); free(orig_cls); free(work_cls); free(lvl); }
        real_fn(font, buf, features, num_features);
        return;
    }
    uint32_t rcount = 0;
    uint32_t max_lvl = 0;
    uint32_t min_odd = 255;
    for (uint32_t i = 0; i < n; ) {
        uint8_t l = lvl[i];
        uint32_t j = i + 1;
        while (j < n && lvl[j] == l) j++;
        runs[rcount++] = (BidiRun){ .lo = i, .hi = j, .level = l };
        if (l > max_lvl) max_lvl = l;
        if ((l & 1u) && l < min_odd) min_odd = l;
        i = j;
    }

    // L2: reverse runs from max_lvl down to min_odd.
    if (min_odd <= max_lvl) {
        for (uint32_t k = max_lvl; k >= min_odd; k--) {
            for (uint32_t i = 0; i < rcount; i++) {
                if (runs[i].level < k) continue;
                uint32_t j = i;
                while (j + 1 < rcount && runs[j + 1].level >= k) j++;
                if (j > i) reverse_runs(runs, i, j);
                i = j;
            }
            if (k == 0) break;
        }
    }

    hb_language_t lang = hb_buffer_get_language(buf);
    hb_buffer_flags_t orig_flags = hb_buffer_get_flags(buf);
    hb_buffer_t *rb = hb_buffer_create();
    hb_glyph_info_t *out_info = NULL;
    hb_glyph_position_t *out_pos = NULL;
    uint32_t out_len = 0, out_cap = 0;
    bool ok = rb != NULL;

    for (uint32_t r = 0; ok && r < rcount; r++) {
        uint32_t lo = runs[r].lo, hi = runs[r].hi;
        bool is_rtl = (runs[r].level & 1u) != 0;

        hb_script_t script = HB_SCRIPT_UNKNOWN;
        for (uint32_t k = lo; k < hi; k++) {
            hb_script_t sc = hb_unicode_script(uf, cps[k]);
            if (sc != HB_SCRIPT_COMMON && sc != HB_SCRIPT_INHERITED && sc != HB_SCRIPT_UNKNOWN) {
                script = sc;
                break;
            }
        }
        if (script == HB_SCRIPT_UNKNOWN) {
            script = is_rtl ? HB_SCRIPT_ARABIC : HB_SCRIPT_LATIN;
        }

        hb_buffer_clear_contents(rb);
        hb_buffer_set_content_type(rb, HB_BUFFER_CONTENT_TYPE_UNICODE);
        for (uint32_t k = lo; k < hi; k++) {
            hb_buffer_add(rb, cps[k], cls_byte[k]);
        }
        hb_buffer_set_direction(rb, is_rtl ? HB_DIRECTION_RTL : HB_DIRECTION_LTR);
        hb_buffer_set_script(rb, script);
        if (lang != HB_LANGUAGE_INVALID) hb_buffer_set_language(rb, lang);
        hb_buffer_flags_t flags = orig_flags & ~(HB_BUFFER_FLAG_BOT | HB_BUFFER_FLAG_EOT);
        if (lo == 0) flags |= HB_BUFFER_FLAG_BOT;
        if (hi == n) flags |= HB_BUFFER_FLAG_EOT;
        hb_buffer_set_flags(rb, flags);

        real_fn(font, rb, features, num_features);

        unsigned int gn = 0;
        const hb_glyph_info_t *gi = hb_buffer_get_glyph_infos(rb, &gn);
        const hb_glyph_position_t *gp = hb_buffer_get_glyph_positions(rb, &gn);
        if (gn > 0 && gi && gp) {
            if (out_len + gn > out_cap) {
                uint32_t ncap = out_cap ? out_cap * 2u : (n + 16u);
                while (ncap < out_len + gn) ncap *= 2u;
                hb_glyph_info_t *ni = realloc(out_info, (size_t)ncap * sizeof(*ni));
                hb_glyph_position_t *np = ni ? realloc(out_pos, (size_t)ncap * sizeof(*np)) : NULL;
                if (!ni || !np) {
                    if (ni) out_info = ni;
                    ok = false;
                    break;
                }
                out_info = ni;
                out_pos = np;
                out_cap = ncap;
            }
            memcpy(out_info + out_len, gi, (size_t)gn * sizeof(*gi));
            memcpy(out_pos + out_len, gp, (size_t)gn * sizeof(*gp));
            out_len += gn;
        }
    }

    if (ok) {
        hb_buffer_clear_contents(buf);
        hb_buffer_set_content_type(buf, HB_BUFFER_CONTENT_TYPE_GLYPHS);
        hb_buffer_set_direction(buf, HB_DIRECTION_LTR);
        if (hb_buffer_set_length(buf, out_len)) {
            unsigned int dummy = 0;
            hb_glyph_info_t *dst_i = hb_buffer_get_glyph_infos(buf, &dummy);
            hb_glyph_position_t *dst_p = hb_buffer_get_glyph_positions(buf, &dummy);
            if (out_len > 0 && dst_i && dst_p) {
                memcpy(dst_i, out_info, (size_t)out_len * sizeof(*out_info));
                memcpy(dst_p, out_pos, (size_t)out_len * sizeof(*out_pos));
            }
        }
    } else {
        // Fallback: shape the whole buffer normally rather than dropping text.
        real_fn(font, buf, features, num_features);
    }

    if (rb) hb_buffer_destroy(rb);
    free(out_info);
    free(out_pos);
    if (use_heap) {
        free(runs);
        free(cps);
        free(cls_byte);
        free(orig_cls);
        free(work_cls);
        free(lvl);
    }
}

#endif
