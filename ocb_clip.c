/* ocb-clip: put the Windows clipboard into a file or onto stdout for ocb.
 *
 * Usage: ocb-clip [picture-out.png]
 *   - If the clipboard holds a picture (PNG format, DIB, or bitmap), the PNG
 *     bytes are written to the file named first (or stdout without one).
 *   - Else if a file was copied, its path goes to stdout (no newline).
 *   - Else if text is there, the text goes to stdout (no added newline).
 *   - Else nothing, exit 0. Exit 1 only when a picture was there but could
 *     not be written. No PowerShell anywhere.
 *
 * Build: clang -O2 -o ocb-clip.exe ocb_clip.c -luser32 -lgdi32 -lshell32
 */
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

/* ---------- a growing byte buffer ---------- */
typedef struct { uint8_t *p; size_t n, cap; } Buf;
static int buf_put(Buf *b, const void *src, size_t n) {
    if (b->n + n > b->cap) {
        size_t cap = b->cap ? b->cap : 8192;
        while (cap < b->n + n) cap *= 2;
        uint8_t *np = (uint8_t *)realloc(b->p, cap);
        if (!np) return 0;
        b->p = np; b->cap = cap;
    }
    memcpy(b->p + b->n, src, n);
    b->n += n;
    return 1;
}
static int buf_byte(Buf *b, uint8_t v) { return buf_put(b, &v, 1); }

/* ---------- CRC32 (PNG chunks) and Adler32 (zlib) ---------- */
static uint32_t crc_table[256];
static int crc_ready = 0;
static void crc_init(void) {
    if (crc_ready) return;
    for (uint32_t i = 0; i < 256; i++) {
        uint32_t c = i;
        for (int k = 0; k < 8; k++) c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
        crc_table[i] = c;
    }
    crc_ready = 1;
}
static uint32_t crc_update(uint32_t c, const uint8_t *p, size_t n) {
    crc_init();
    c ^= 0xFFFFFFFFu;
    for (size_t i = 0; i < n; i++) c = crc_table[(c ^ p[i]) & 0xFF] ^ (c >> 8);
    return c ^ 0xFFFFFFFFu;
}
static uint32_t adler32(const uint8_t *p, size_t n) {
    uint32_t a = 1, b = 0;
    while (n) {
        size_t k = n < 5552 ? n : 5552;
        n -= k;
        while (k--) { a += *p++; b += a; }
        a %= 65521; b %= 65521;
    }
    return (b << 16) | a;
}

/* ---------- DEFLATE, one fixed-Huffman block, greedy LZ77 ---------- */
typedef struct { Buf out; uint32_t bits; int nbits; } Bitw;
static void bw_bits(Bitw *w, uint32_t v, int n) {
    w->bits |= v << w->nbits;
    w->nbits += n;
    while (w->nbits >= 8) {
        buf_byte(&w->out, (uint8_t)(w->bits & 0xFF));
        w->bits >>= 8;
        w->nbits -= 8;
    }
}
static uint32_t bitrev(uint32_t v, int n) {
    uint32_t r = 0;
    for (int i = 0; i < n; i++) { r = (r << 1) | (v & 1); v >>= 1; }
    return r;
}
static void bw_code(Bitw *w, uint32_t code, int n) { bw_bits(w, bitrev(code, n), n); }

static void bw_literal(Bitw *w, uint32_t sym) {
    if (sym < 144) bw_code(w, 0x30 + sym, 8);
    else if (sym < 256) bw_code(w, 0x190 + (sym - 144), 9);
    else if (sym < 280) bw_code(w, sym - 256, 7);
    else bw_code(w, 0xC0 + (sym - 280), 8);
}
static const int LEN_BASE[29] = {3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258};
static const int LEN_EXTRA[29] = {0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0};
static const int DIST_BASE[30] = {1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577};
static const int DIST_EXTRA[30] = {0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13};

static void bw_match(Bitw *w, int len, int dist) {
    int i = 28;
    while (i > 0 && LEN_BASE[i] > len) i--;
    if (len == 258) i = 28;
    bw_literal(w, (uint32_t)(257 + i));
    if (LEN_EXTRA[i]) bw_bits(w, (uint32_t)(len - LEN_BASE[i]), LEN_EXTRA[i]);
    int d = 0;
    while (d < 29 && DIST_BASE[d + 1] <= dist) d++;
    bw_code(w, (uint32_t)d, 5);
    if (DIST_EXTRA[d]) bw_bits(w, (uint32_t)(dist - DIST_BASE[d]), DIST_EXTRA[d]);
}

static uint32_t hash3(const uint8_t *p) {
    uint32_t v = (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16);
    return ((v ^ (v >> 9)) * 0x9E3779B1u >> 19) & 8191u;
}

/* Compresses `in` into a zlib stream appended to `out`. Matches never reach
 * back further than the current 1 MiB chunk, which bounds the chain table. */
static int zlib_compress(Buf *out, const uint8_t *in, size_t n) {
    Bitw w;
    memset(&w, 0, sizeof(w));
    if (!buf_byte(out, 0x78) || !buf_byte(out, 0x9C)) return 0;
    bw_bits(&w, 1, 1); /* BFINAL */
    bw_bits(&w, 1, 2); /* BTYPE = fixed Huffman */
    const size_t CHUNK = 1u << 20;
    int32_t *heads = (int32_t *)malloc(8192 * sizeof(int32_t));
    int32_t *prev = (int32_t *)malloc(CHUNK * sizeof(int32_t));
    if (!heads || !prev) { free(heads); free(prev); return 0; }
    size_t pos = 0;
    while (pos < n) {
        size_t chunk = n - pos < CHUNK ? n - pos : CHUNK;
        const uint8_t *base = in + pos;
        for (int i = 0; i < 8192; i++) heads[i] = -1;
        size_t i = 0;
        while (i < chunk) {
            int best_len = 0, best_dist = 0;
            if (i + 3 <= chunk) {
                uint32_t h = hash3(base + i);
                int32_t cand = heads[h];
                int tries = 0;
                while (cand >= 0 && tries < 32) {
                    size_t at = (size_t)cand;
                    /* A distance past 32768 cannot be coded; coding one anyway
                     * (as this did for big pictures) makes decoders refuse all. */
                    if (i - at <= 32768) {
                        size_t room = chunk - i;
                        size_t len = 0, maxlen = room < 258 ? room : 258;
                        while (len < maxlen && base[at + len] == base[i + len]) len++;
                        if (len >= 3 && (int)len > best_len) {
                            best_len = (int)len;
                            best_dist = (int)(i - at);
                            if (len >= 258) break;
                        }
                    }
                    cand = prev[at];
                    tries++;
                }
                prev[i] = heads[h];
                heads[h] = (int32_t)i;
                /* Remember the positions inside a match too, so the next
                 * search can start mid-run. */
                for (size_t k = 1; k < (size_t)best_len && i + k + 3 <= chunk; k++) {
                    uint32_t hh = hash3(base + i + k);
                    prev[i + k] = heads[hh];
                    heads[hh] = (int32_t)(i + k);
                }
            }
            if (best_len >= 3) {
                bw_match(&w, best_len, best_dist);
                i += (size_t)best_len;
            } else {
                bw_literal(&w, base[i]);
                i += 1;
            }
        }
        pos += chunk;
    }
    free(heads);
    free(prev);
    bw_literal(&w, 256);
    if (w.nbits > 0) buf_byte(&w.out, (uint8_t)(w.bits & 0xFF));
    if (w.out.n && !buf_put(out, w.out.p, w.out.n)) { free(w.out.p); return 0; }
    free(w.out.p);
    uint32_t ad = adler32(in, n);
    uint8_t tail[4] = {(uint8_t)(ad >> 24), (uint8_t)(ad >> 16), (uint8_t)(ad >> 8), (uint8_t)ad};
    return buf_put(out, tail, 4);
}

/* ---------- PNG writing ---------- */
static int png_chunk(Buf *png, const char type[4], const uint8_t *data, size_t n) {
    uint8_t lenb[4] = {(uint8_t)(n >> 24), (uint8_t)(n >> 16), (uint8_t)(n >> 8), (uint8_t)n};
    if (!buf_put(png, lenb, 4) || !buf_put(png, type, 4)) return 0;
    uint32_t c = crc_update(0, (const uint8_t *)type, 4);
    if (n) {
        if (!buf_put(png, data, n)) return 0;
        c = crc_update(c, data, n);
    }
    uint8_t crcb[4] = {(uint8_t)(c >> 24), (uint8_t)(c >> 16), (uint8_t)(c >> 8), (uint8_t)c};
    return buf_put(png, crcb, 4);
}

/* rgba: w*h*4 bytes, top row first. Writes a PNG to `path`, or stdout when
 * path is NULL. Returns 1 on success. */
static int write_png(const char *path, const uint8_t *rgba, uint32_t w, uint32_t h) {
    size_t stride = (size_t)w * 4;
    size_t raw_n = (stride + 1) * (size_t)h;
    uint8_t *raw = (uint8_t *)malloc(raw_n ? raw_n : 1);
    if (!raw) return 0;
    for (uint32_t y = 0; y < h; y++) {
        uint8_t *row = raw + (size_t)y * (stride + 1);
        row[0] = 0;
        memcpy(row + 1, rgba + (size_t)y * stride, stride);
    }
    Buf png, idat;
    memset(&png, 0, sizeof(png));
    memset(&idat, 0, sizeof(idat));
    static const uint8_t SIG[8] = {137, 80, 78, 71, 13, 10, 26, 10};
    int ok = buf_put(&png, SIG, 8);
    uint8_t ihdr[13] = {(uint8_t)(w >> 24), (uint8_t)(w >> 16), (uint8_t)(w >> 8), (uint8_t)w,
                        (uint8_t)(h >> 24), (uint8_t)(h >> 16), (uint8_t)(h >> 8), (uint8_t)h,
                        8, 6, 0, 0, 0};
    ok = ok && png_chunk(&png, "IHDR", ihdr, 13);
    ok = ok && zlib_compress(&idat, raw, raw_n);
    ok = ok && png_chunk(&png, "IDAT", idat.p, idat.n);
    ok = ok && png_chunk(&png, "IEND", NULL, 0);
    free(raw);
    free(idat.p);
    if (!ok || !png.p) { free(png.p); return 0; }
    if (path) {
        FILE *f = fopen(path, "wb");
        if (!f) { free(png.p); return 0; }
        size_t put = fwrite(png.p, 1, png.n, f);
        int bad = fclose(f) != 0 || put != png.n;
        free(png.p);
        return !bad;
    }
    size_t put = fwrite(png.p, 1, png.n, stdout);
    free(png.p);
    return put == png.n;
}

/* ---------- clipboard sources ---------- */
static int write_bytes(const char *path, const uint8_t *p, size_t n) {
    if (path) {
        FILE *f = fopen(path, "wb");
        if (!f) return 0;
        size_t put = fwrite(p, 1, n, f);
        int bad = fclose(f) != 0 || put != n;
        return !bad;
    }
    return fwrite(p, 1, n, stdout) == n;
}

/* Global memory handle to bytes; length from GlobalSize. */
static int handle_bytes(HANDLE hd, const uint8_t **p, size_t *n) {
    *p = (const uint8_t *)GlobalLock(hd);
    if (!*p) return 0;
    *n = GlobalSize(hd);
    return 1;
}

/* Converts one DIB (24/32bpp, either direction) to top-down RGBA. */
static uint8_t *dib_to_rgba(const uint8_t *dib, size_t n, uint32_t *w, uint32_t *h) {
    if (n < 40) return NULL;
    const BITMAPINFOHEADER *bi = (const BITMAPINFOHEADER *)dib;
    if (bi->biPlanes != 1 || (bi->biBitCount != 24 && bi->biBitCount != 32)) return NULL;
    if (bi->biWidth <= 0 || bi->biHeight == 0) return NULL;
    uint32_t width = (uint32_t)bi->biWidth;
    uint32_t height = bi->biHeight < 0 ? (uint32_t)(-bi->biHeight) : (uint32_t)bi->biHeight;
    int top_down = bi->biHeight < 0;
    if ((uint64_t)width * height > 100ull * 1000 * 1000) return NULL;
    size_t stride = (((size_t)width * bi->biBitCount) + 31) / 32 * 4;
    const uint8_t *bits = dib + bi->biSize;
    if (bits + stride * height > dib + n) return NULL;
    uint8_t *rgba = (uint8_t *)malloc((size_t)width * height * 4);
    if (!rgba) return NULL;
    int any_alpha = 0;
    for (uint32_t y = 0; y < height; y++) {
        const uint8_t *row = bits + (top_down ? y : (height - 1 - y)) * stride;
        uint8_t *dst = rgba + (size_t)y * width * 4;
        if (bi->biBitCount == 32) {
            for (uint32_t x = 0; x < width; x++) {
                dst[x * 4 + 0] = row[x * 4 + 2];
                dst[x * 4 + 1] = row[x * 4 + 1];
                dst[x * 4 + 2] = row[x * 4 + 0];
                dst[x * 4 + 3] = row[x * 4 + 3];
                if (row[x * 4 + 3]) any_alpha = 1;
            }
        } else {
            for (uint32_t x = 0; x < width; x++) {
                dst[x * 4 + 0] = row[x * 3 + 2];
                dst[x * 4 + 1] = row[x * 3 + 1];
                dst[x * 4 + 2] = row[x * 3 + 0];
                dst[x * 4 + 3] = 255;
            }
            any_alpha = 1;
        }
    }
    if (!any_alpha) {
        for (uint64_t i = 3; i < (uint64_t)width * height * 4; i += 4) rgba[i] = 255;
    }
    *w = width;
    *h = height;
    return rgba;
}

static int picture_from_dib(const char *path) {
    HANDLE hd = GetClipboardData(CF_DIBV5);
    if (!hd) hd = GetClipboardData(CF_DIB);
    if (!hd) return 0;
    const uint8_t *p;
    size_t n;
    if (!handle_bytes(hd, &p, &n)) return 0;
    uint32_t w, h;
    uint8_t *rgba = dib_to_rgba(p, n, &w, &h);
    GlobalUnlock(hd);
    if (!rgba) return 0;
    int ok = write_png(path, rgba, w, h);
    free(rgba);
    return ok ? 2 : 1; /* 2 done, 1 was a picture but unwritable */
}

static int picture_from_bitmap(const char *path) {
    HANDLE hd = GetClipboardData(CF_BITMAP);
    if (!hd) return 0;
    BITMAP bm;
    HDC dc = GetDC(NULL);
    if (!dc) return 0;
    int ok = 0;
    uint8_t *rgba = NULL;
    if (GetObject(hd, sizeof(bm), &bm) && bm.bmWidth > 0 && bm.bmHeight > 0
        && bm.bmWidth <= 20000 && bm.bmHeight <= 20000) {
        uint32_t w = (uint32_t)bm.bmWidth, h = (uint32_t)bm.bmHeight;
        rgba = (uint8_t *)malloc((size_t)w * h * 4);
        BITMAPINFO bi;
        memset(&bi, 0, sizeof(bi));
        bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bi.bmiHeader.biWidth = (LONG)w;
        bi.bmiHeader.biHeight = -(LONG)h;
        bi.bmiHeader.biPlanes = 1;
        bi.bmiHeader.biBitCount = 32;
        HGDIOBJ old = SelectObject(dc, (HGDIOBJ)hd);
        int got = GetDIBits(dc, (HBITMAP)hd, 0, h, rgba, &bi, DIB_RGB_COLORS);
        SelectObject(dc, old);
        if (got == (int)h) {
            int any_alpha = 0;
            for (uint64_t i = 3; i < (uint64_t)w * h * 4; i += 4) if (rgba[i]) { any_alpha = 1; break; }
            for (uint64_t i = 0; i < (uint64_t)w * h * 4; i += 4) {
                uint8_t r = rgba[i], b = rgba[i + 2];
                rgba[i] = b; rgba[i + 2] = r;
                if (!any_alpha) rgba[i + 3] = 255;
            }
            ok = write_png(path, rgba, w, h) ? 2 : 1;
        }
    }
    free(rgba);
    ReleaseDC(NULL, dc);
    return ok;
}

static void print_utf8(const wchar_t *s, size_t chars) {
    int bytes = WideCharToMultiByte(CP_UTF8, 0, s, (int)chars, NULL, 0, NULL, NULL);
    if (bytes <= 0) return;
    char *buf = (char *)malloc((size_t)bytes);
    if (!buf) return;
    WideCharToMultiByte(CP_UTF8, 0, s, (int)chars, buf, bytes, NULL, NULL);
    fwrite(buf, 1, (size_t)bytes, stdout);
    free(buf);
}

int main(int argc, char **argv) {
    const char *path = argc > 1 ? argv[1] : NULL;
    int opened = 0;
    for (int t = 0; t < 10 && !opened; t++) { opened = OpenClipboard(NULL); if (!opened) Sleep(50); }
    if (!opened) return 1;

    int done = 0;
    /* A raw PNG, when some program put one there, needs no decoding. */
    UINT png_fmt = RegisterClipboardFormatA("PNG");
    if (png_fmt && IsClipboardFormatAvailable(png_fmt)) {
        HANDLE hd = GetClipboardData(png_fmt);
        const uint8_t *p;
        size_t n;
        if (hd && handle_bytes(hd, &p, &n) && n >= 8 && memcmp(p, "\x89PNG\r\n\x1a\n", 8) == 0) {
            done = write_bytes(path, p, n) ? 2 : 1;
            GlobalUnlock(hd);
        }
    }
    if (!done) done = picture_from_dib(path);
    if (!done) done = picture_from_bitmap(path);
    if (!done && IsClipboardFormatAvailable(CF_HDROP)) {
        HANDLE hd = GetClipboardData(CF_HDROP);
        if (hd) {
            wchar_t buf[MAX_PATH];
            UINT got = DragQueryFileW((HDROP)hd, 0, buf, MAX_PATH);
            if (got) {
                print_utf8(buf, got);
                done = 2;
            }
        }
    }
    if (!done && IsClipboardFormatAvailable(CF_UNICODETEXT)) {
        HANDLE hd = GetClipboardData(CF_UNICODETEXT);
        const uint8_t *p;
        size_t n;
        if (hd && handle_bytes(hd, &p, &n)) {
            print_utf8((const wchar_t *)p, n / sizeof(wchar_t));
            GlobalUnlock(hd);
            done = 2;
        }
    }
    CloseClipboard();
    if (done == 2) return 0;
    if (done == 1) return 1;
    return 0;
}
