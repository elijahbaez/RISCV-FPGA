#include <stdint.h>

#define MMIO_LED      (*(volatile uint32_t *)0x20000000u)
#define MMIO_SEG_HEX  (*(volatile uint32_t *)0x20000004u)
#define MMIO_SW       (*(volatile uint32_t *)0x20000008u)
#define MMIO_SPI_STAT (*(volatile uint32_t *)0x2000000Cu)
#define MMIO_SPI_ACK  (*(volatile uint32_t *)0x20000010u)

#define BENCH_OUT     ((volatile uint32_t *)0x10000000u)
#define SPI_IN_BUF    ((volatile int8_t   *)0x10000100u)
#define VRAM_BASE     ((volatile uint32_t *)0x30000000u)

#define VGA_W         640u
#define VGA_H         480u
#define VGA_WORDS_ROW 40u   // 640 pixels / 16 pixels per 32-bit word (2bpp)

#define COL_BG        0u
#define COL_WHITE     1u
#define COL_SCALAR    2u
#define COL_SIMD      3u

#define MAC4_S8(rd, rs1, rs2) \
    __asm__ volatile(".insn r 0x0b, 0, 0, %0, %1, %2" : "+r"(rd) : "r"(rs1), "r"(rs2))

static inline uint32_t read_mcycle(void) {
    uint32_t v;
    __asm__ volatile("csrr %0, mcycle" : "=r"(v));
    return v;
}

static inline uint32_t read_minstret(void) {
    uint32_t v;
    __asm__ volatile("csrr %0, minstret" : "=r"(v));
    return v;
}

#define N_IN   64
#define N_HID  16
#define N_OUT  4

static const int8_t __attribute__((aligned(4))) g_default_input[N_IN] = {
     18, -22,  35,  12, -14,  29,  41,  -8,  15,  33, -19,   7,  24, -31,  11,  45,
    -12,  27, -38,  19,   6, -25,  31,  14, -40,  21,  16,  -9,  37, -17,  28,  -5,
     22,  11, -29,  36, -13,  18, -24,  42,   9, -34,  26,  17, -21,  30,  -7,  25,
    -16,  39, -11,  20,  32, -27,  13,  -6,  44, -18,  23,  10, -35,  29,  -4,  19
};

static const int8_t __attribute__((aligned(4))) g_w1[N_HID][N_IN] = {
#define ROW_PATTERN(r) { \
    (int8_t)((((r)*7 +  3) & 0x3F) - 32), (int8_t)((((r)*11 +  5) & 0x3F) - 32), \
    (int8_t)((((r)*13 +  7) & 0x3F) - 32), (int8_t)((((r)*17 + 11) & 0x3F) - 32), \
    (int8_t)((((r)*19 + 13) & 0x3F) - 32), (int8_t)((((r)*23 + 17) & 0x3F) - 32), \
    (int8_t)((((r)*29 + 19) & 0x3F) - 32), (int8_t)((((r)*31 + 23) & 0x3F) - 32), \
    (int8_t)((((r)*37 + 29) & 0x3F) - 32), (int8_t)((((r)*41 + 31) & 0x3F) - 32), \
    (int8_t)((((r)*43 + 37) & 0x3F) - 32), (int8_t)((((r)*47 + 41) & 0x3F) - 32), \
    (int8_t)((((r)*53 + 43) & 0x3F) - 32), (int8_t)((((r)*59 + 47) & 0x3F) - 32), \
    (int8_t)((((r)*61 + 53) & 0x3F) - 32), (int8_t)((((r)* 5 + 59) & 0x3F) - 32), \
    (int8_t)((((r)* 9 +  1) & 0x3F) - 32), (int8_t)((((r)*15 +  9) & 0x3F) - 32), \
    (int8_t)((((r)*21 + 15) & 0x3F) - 32), (int8_t)((((r)*25 + 21) & 0x3F) - 32), \
    (int8_t)((((r)*27 + 25) & 0x3F) - 32), (int8_t)((((r)*33 + 27) & 0x3F) - 32), \
    (int8_t)((((r)*35 + 33) & 0x3F) - 32), (int8_t)((((r)*39 + 35) & 0x3F) - 32), \
    (int8_t)((((r)*45 + 39) & 0x3F) - 32), (int8_t)((((r)*49 + 45) & 0x3F) - 32), \
    (int8_t)((((r)*51 + 49) & 0x3F) - 32), (int8_t)((((r)*55 + 51) & 0x3F) - 32), \
    (int8_t)((((r)*57 + 55) & 0x3F) - 32), (int8_t)((((r)*63 + 57) & 0x3F) - 32), \
    (int8_t)((((r)* 3 + 61) & 0x3F) - 32), (int8_t)((((r)* 7 + 13) & 0x3F) - 32), \
    (int8_t)((((r)*11 + 19) & 0x3F) - 32), (int8_t)((((r)*13 + 23) & 0x3F) - 32), \
    (int8_t)((((r)*17 + 29) & 0x3F) - 32), (int8_t)((((r)*19 + 31) & 0x3F) - 32), \
    (int8_t)((((r)*23 + 37) & 0x3F) - 32), (int8_t)((((r)*29 + 41) & 0x3F) - 32), \
    (int8_t)((((r)*31 + 43) & 0x3F) - 32), (int8_t)((((r)*37 + 47) & 0x3F) - 32), \
    (int8_t)((((r)*41 + 53) & 0x3F) - 32), (int8_t)((((r)*43 + 59) & 0x3F) - 32), \
    (int8_t)((((r)*47 +  3) & 0x3F) - 32), (int8_t)((((r)*53 +  7) & 0x3F) - 32), \
    (int8_t)((((r)*59 + 11) & 0x3F) - 32), (int8_t)((((r)*61 + 17) & 0x3F) - 32), \
    (int8_t)((((r)* 5 + 23) & 0x3F) - 32), (int8_t)((((r)* 9 + 29) & 0x3F) - 32), \
    (int8_t)((((r)*15 + 31) & 0x3F) - 32), (int8_t)((((r)*21 + 37) & 0x3F) - 32), \
    (int8_t)((((r)*25 + 41) & 0x3F) - 32), (int8_t)((((r)*27 + 43) & 0x3F) - 32), \
    (int8_t)((((r)*33 + 47) & 0x3F) - 32), (int8_t)((((r)*35 + 53) & 0x3F) - 32), \
    (int8_t)((((r)*39 + 59) & 0x3F) - 32), (int8_t)((((r)*45 +  5) & 0x3F) - 32), \
    (int8_t)((((r)*49 + 11) & 0x3F) - 32), (int8_t)((((r)*51 + 17) & 0x3F) - 32), \
    (int8_t)((((r)*55 + 23) & 0x3F) - 32), (int8_t)((((r)*57 + 29) & 0x3F) - 32), \
    (int8_t)((((r)*63 + 31) & 0x3F) - 32), (int8_t)((((r)* 3 + 37) & 0x3F) - 32), \
    (int8_t)((((r)* 7 + 41) & 0x3F) - 32), (int8_t)((((r)*11 + 43) & 0x3F) - 32)  \
}
    ROW_PATTERN(0),  ROW_PATTERN(1),  ROW_PATTERN(2),  ROW_PATTERN(3),
    ROW_PATTERN(4),  ROW_PATTERN(5),  ROW_PATTERN(6),  ROW_PATTERN(7),
    ROW_PATTERN(8),  ROW_PATTERN(9),  ROW_PATTERN(10), ROW_PATTERN(11),
    ROW_PATTERN(12), ROW_PATTERN(13), ROW_PATTERN(14), ROW_PATTERN(15)
};

static const int32_t g_b1[N_HID] = {
    120, -80, 45, 200, -150, 60, 10, -40, 95, -110, 30, 175, -25, 85, -60, 140
};

static const int8_t __attribute__((aligned(4))) g_w2[N_OUT][N_HID] = {
    {  14, -21,  32,  -9,  18,  27, -15,  11, -28,  19,  24, -12,  35,  -7,  16, -22 },
    { -18,  25, -11,  30, -24,  13,  29, -17,  20, -31,  15,  22, -14,  26, -19,  12 },
    {  27,  16, -23,  19,  31, -14, -20,  28,  12, -25,  17,  33, -10,  15,  24, -29 },
    { -12, -19,  21,  26, -15, -22,  34,  14, -18,  29, -27,  11,  23, -30,  18,  20 }
};

static const int32_t g_b2[N_OUT] = { 10, -25, 50, -15 };

static inline int8_t relu_quant_s8(int32_t acc) {
    if (acc <= 0) return 0;
    int32_t q = acc >> 7;
    return (q > 127) ? 127 : (int8_t)q;
}

__attribute__((noinline))
static void infer_scalar(const int8_t *x, int32_t *out_scores) {
    int8_t hidden[N_HID] __attribute__((aligned(4)));
    for (uint32_t h = 0; h < N_HID; h++) {
        int32_t acc = g_b1[h];
        const int8_t *w = g_w1[h];
        for (uint32_t i = 0; i < N_IN; i++) {
            acc += (int32_t)w[i] * (int32_t)x[i];
        }
        hidden[h] = relu_quant_s8(acc);
    }
    for (uint32_t o = 0; o < N_OUT; o++) {
        int32_t acc = g_b2[o];
        const int8_t *w = g_w2[o];
        for (uint32_t h = 0; h < N_HID; h++) {
            acc += (int32_t)w[h] * (int32_t)hidden[h];
        }
        out_scores[o] = acc;
    }
}

__attribute__((noinline))
static void infer_simd(const int8_t *x, int32_t *out_scores) {
    int8_t hidden[N_HID] __attribute__((aligned(4)));
    const uint32_t *x4 = (const uint32_t *)x;
    for (uint32_t h = 0; h < N_HID; h++) {
        int32_t acc = g_b1[h];
        const uint32_t *w4 = (const uint32_t *)g_w1[h];
        for (uint32_t i = 0; i < (N_IN / 4); i += 4) {
            uint32_t w_a = w4[i + 0], x_a = x4[i + 0];
            uint32_t w_b = w4[i + 1], x_b = x4[i + 1];
            uint32_t w_c = w4[i + 2], x_c = x4[i + 2];
            uint32_t w_d = w4[i + 3], x_d = x4[i + 3];
            MAC4_S8(acc, w_a, x_a);
            MAC4_S8(acc, w_b, x_b);
            MAC4_S8(acc, w_c, x_c);
            MAC4_S8(acc, w_d, x_d);
        }
        hidden[h] = relu_quant_s8(acc);
    }
    const uint32_t *h4 = (const uint32_t *)hidden;
    for (uint32_t o = 0; o < N_OUT; o++) {
        int32_t acc = g_b2[o];
        const uint32_t *w4 = (const uint32_t *)g_w2[o];
        uint32_t w_a = w4[0], h_a = h4[0];
        uint32_t w_b = w4[1], h_b = h4[1];
        uint32_t w_c = w4[2], h_c = h4[2];
        uint32_t w_d = w4[3], h_d = h4[3];
        MAC4_S8(acc, w_a, h_a);
        MAC4_S8(acc, w_b, h_b);
        MAC4_S8(acc, w_c, h_c);
        MAC4_S8(acc, w_d, h_d);
        out_scores[o] = acc;
    }
}

// ---------------------------------------------------------------------------
// 640x480 @ 2bpp VRAM Drawing Primitives + Minimal 5x7 Font
// ---------------------------------------------------------------------------
static void vga_fill_rect(uint32_t x, uint32_t y, uint32_t w, uint32_t h, uint32_t color) {
    if (x >= VGA_W || y >= VGA_H || w == 0 || h == 0) return;
    if (x + w > VGA_W) w = VGA_W - x;
    if (y + h > VGA_H) h = VGA_H - y;

    uint32_t fill_word = (color & 0x3u) * 0x55555555u;
    uint32_t x_end = x + w;
    uint32_t w_first = x >> 4;
    uint32_t w_last  = (x_end - 1u) >> 4;

    uint32_t lmask = 0xFFFFFFFFu << ((x & 15u) * 2u);
    uint32_t rem_end = x_end & 15u;
    uint32_t rmask = (rem_end == 0u) ? 0xFFFFFFFFu : ((1u << (rem_end * 2u)) - 1u);

    for (uint32_t row = y; row < y + h; row++) {
        volatile uint32_t *row_ptr = VRAM_BASE + row * VGA_WORDS_ROW;
        if (w_first == w_last) {
            uint32_t mask = lmask & rmask;
            row_ptr[w_first] = (row_ptr[w_first] & ~mask) | (fill_word & mask);
        } else {
            if ((x & 15u) != 0u) {
                row_ptr[w_first] = (row_ptr[w_first] & ~lmask) | (fill_word & lmask);
                for (uint32_t wi = w_first + 1u; wi < w_last; wi++) row_ptr[wi] = fill_word;
            } else {
                for (uint32_t wi = w_first; wi < w_last; wi++) row_ptr[wi] = fill_word;
            }
            if (rem_end != 0u) {
                row_ptr[w_last] = (row_ptr[w_last] & ~rmask) | (fill_word & rmask);
            } else {
                row_ptr[w_last] = fill_word;
            }
        }
    }
}

static inline void vga_plot_2x2(uint32_t x, uint32_t y, uint32_t color) {
    uint32_t wi = y * VGA_WORDS_ROW + (x >> 4);
    uint32_t sh = (x & 15u) * 2u;
    uint32_t mask = 0xFu << sh;
    uint32_t bits = ((color & 3u) | ((color & 3u) << 2)) << sh;
    VRAM_BASE[wi] = (VRAM_BASE[wi] & ~mask) | bits;
    VRAM_BASE[wi + VGA_WORDS_ROW] = (VRAM_BASE[wi + VGA_WORDS_ROW] & ~mask) | bits;
}

// 5-column x 7-row uppercase + digit bitmap font (LSB = top row)
static const uint8_t *glyph_lookup(char c) {
    static const uint8_t g_spc[5] = {0x00,0x00,0x00,0x00,0x00};
    static const uint8_t g_dot[5] = {0x00,0x60,0x60,0x00,0x00};
    static const uint8_t g_col[5] = {0x00,0x36,0x36,0x00,0x00};
    static const uint8_t g_dsh[5] = {0x08,0x08,0x08,0x08,0x08};
    static const uint8_t g_pls[5] = {0x08,0x08,0x3E,0x08,0x08};
    static const uint8_t g_dig[10][5] = {
        {0x3E,0x51,0x49,0x45,0x3E}, {0x00,0x42,0x7F,0x40,0x00},
        {0x42,0x61,0x51,0x49,0x46}, {0x21,0x41,0x45,0x4B,0x31},
        {0x18,0x14,0x12,0x7F,0x10}, {0x27,0x45,0x45,0x45,0x39},
        {0x3C,0x4A,0x49,0x49,0x30}, {0x01,0x71,0x09,0x05,0x03},
        {0x36,0x49,0x49,0x49,0x36}, {0x06,0x49,0x49,0x29,0x1E}
    };
    static const uint8_t g_alpha[26][5] = {
        {0x7E,0x11,0x11,0x11,0x7E}, {0x7F,0x49,0x49,0x49,0x36}, // A, B
        {0x3E,0x41,0x41,0x41,0x22}, {0x7F,0x41,0x41,0x22,0x1C}, // C, D
        {0x7F,0x49,0x49,0x49,0x41}, {0x7F,0x09,0x09,0x09,0x01}, // E, F
        {0x3E,0x41,0x49,0x49,0x7A}, {0x7F,0x08,0x08,0x08,0x7F}, // G, H
        {0x00,0x41,0x7F,0x41,0x00}, {0x20,0x40,0x41,0x3F,0x01}, // I, J
        {0x7F,0x08,0x14,0x22,0x41}, {0x7F,0x40,0x40,0x40,0x40}, // K, L
        {0x7F,0x02,0x0C,0x02,0x7F}, {0x7F,0x04,0x08,0x10,0x7F}, // M, N
        {0x3E,0x41,0x41,0x41,0x3E}, {0x7F,0x09,0x09,0x09,0x06}, // O, P
        {0x3E,0x41,0x51,0x21,0x5E}, {0x7F,0x09,0x19,0x29,0x46}, // Q, R
        {0x46,0x49,0x49,0x49,0x31}, {0x01,0x01,0x7F,0x01,0x01}, // S, T
        {0x3F,0x40,0x40,0x40,0x3F}, {0x1F,0x20,0x40,0x20,0x1F}, // U, V
        {0x3F,0x40,0x38,0x40,0x3F}, {0x63,0x14,0x08,0x14,0x63}, // W, X
        {0x07,0x08,0x70,0x08,0x07}, {0x61,0x51,0x49,0x45,0x43}  // Y, Z
    };
    if (c >= '0' && c <= '9') return g_dig[c - '0'];
    if (c >= 'A' && c <= 'Z') return g_alpha[c - 'A'];
    if (c >= 'a' && c <= 'z') return g_alpha[c - 'a'];
    if (c == '.') return g_dot;
    if (c == ':') return g_col;
    if (c == '-') return g_dsh;
    if (c == '+') return g_pls;
    return g_spc;
}

static void vga_draw_char_2x(uint32_t x, uint32_t y, char c, uint32_t color) {
    const uint8_t *cols = glyph_lookup(c);
    uint32_t bx = x & ~1u; // Keep 2-pixel aligned for fast 2x2 write
    for (uint32_t cx = 0; cx < 5u; cx++) {
        uint8_t col_bits = cols[cx];
        for (uint32_t cy = 0; cy < 7u; cy++) {
            uint32_t px = (col_bits & (1u << cy)) ? color : COL_BG;
            vga_plot_2x2(bx + cx * 2u, y + cy * 2u, px);
        }
    }
}

static void vga_draw_str(uint32_t x, uint32_t y, const char *s, uint32_t color) {
    while (*s) {
        vga_draw_char_2x(x, y, *s++, color);
        x += 12u;
    }
}

static void vga_draw_uint(uint32_t x, uint32_t y, uint32_t val, uint32_t digits, uint32_t color) {
    char buf[12];
    for (int i = (int)digits - 1; i >= 0; i--) {
        buf[i] = (char)('0' + (val % 10u));
        val /= 10u;
    }
    buf[digits] = '\0';
    vga_draw_str(x, y, buf, color);
}

static uint32_t to_bcd4(uint32_t val) {
    if (val > 9999u) val = 9999u;
    uint32_t d0 = val % 10u; val /= 10u;
    uint32_t d1 = val % 10u; val /= 10u;
    uint32_t d2 = val % 10u; val /= 10u;
    uint32_t d3 = val % 10u;
    return (d3 << 12) | (d2 << 8) | (d1 << 4) | d0;
}

static uint32_t argmax4(const int32_t *scores) {
    uint32_t best = 0;
    for (uint32_t i = 1; i < N_OUT; i++) {
        if (scores[i] > scores[best]) best = i;
    }
    return best;
}

static void draw_vga_static_frame(void) {
    vga_fill_rect(0, 0, VGA_W, VGA_H, COL_BG);
    vga_fill_rect(20, 16, 600, 4, COL_WHITE);
    vga_draw_str(24, 30, "RISCV RV32IM + MAC4.S8 AI TELEMETRY", COL_WHITE);
    vga_fill_rect(20, 52, 600, 2, COL_WHITE);

    vga_draw_str(24, 80,  "SCALAR RV32IM", COL_SCALAR);
    vga_draw_str(24, 180, "SIMD MAC4.S8",  COL_SIMD);

    vga_fill_rect(20, 286, 600, 2, COL_WHITE);
    vga_draw_str(24, 304, "SPEEDUP:", COL_WHITE);
    vga_draw_str(24, 336, "CLASS  :", COL_WHITE);
    vga_draw_str(24, 368, "MODE   :", COL_WHITE);
    vga_draw_str(24, 400, "SPI RX :", COL_WHITE);
    vga_fill_rect(20, 456, 600, 4, COL_WHITE);
}

static void update_vga_metrics(
    uint32_t sc_cyc, uint32_t sc_ins,
    uint32_t sm_cyc, uint32_t sm_ins,
    uint32_t pred, uint32_t use_simd,
    uint32_t spi_rx, uint32_t spi_done
) {
    // Draw proportional cycle bars (max bar width = 480 px at scalar baseline)
    uint32_t sm_bar_w = (sc_cyc != 0u) ? ((sm_cyc * 480u) / sc_cyc) : 40u;
    if (sm_bar_w < 8u) sm_bar_w = 8u;
    if (sm_bar_w > 480u) sm_bar_w = 480u;

    vga_fill_rect(24, 104, 480, 32, COL_SCALAR);
    vga_fill_rect(24, 204, 480, 32, COL_BG);
    vga_fill_rect(24, 204, sm_bar_w, 32, COL_SIMD);

    // Cycle, Instret, IPC x100 readouts
    uint32_t sc_ipc_x100 = (sc_cyc != 0u) ? ((sc_ins * 100u) / sc_cyc) : 0u;
    uint32_t sm_ipc_x100 = (sm_cyc != 0u) ? ((sm_ins * 100u) / sm_cyc) : 0u;
    uint32_t spd_x100    = (sm_cyc != 0u) ? ((sc_cyc * 100u) / sm_cyc) : 0u;

    vga_draw_str (24,  144, "CYC:", COL_WHITE);
    vga_draw_uint(74,  144, sc_cyc, 5, COL_SCALAR);
    vga_draw_str (160, 144, "INST:", COL_WHITE);
    vga_draw_uint(222, 144, sc_ins, 5, COL_SCALAR);
    vga_draw_str (308, 144, "IPC:0.", COL_WHITE);
    vga_draw_uint(380, 144, sc_ipc_x100 % 100u, 2, COL_SCALAR);

    vga_draw_str (24,  244, "CYC:", COL_WHITE);
    vga_draw_uint(74,  244, sm_cyc, 5, COL_SIMD);
    vga_draw_str (160, 244, "INST:", COL_WHITE);
    vga_draw_uint(222, 244, sm_ins, 5, COL_SIMD);
    vga_draw_str (308, 244, "IPC:0.", COL_WHITE);
    vga_draw_uint(380, 244, sm_ipc_x100 % 100u, 2, COL_SIMD);

    // Bottom numeric summary
    vga_draw_uint(132, 304, spd_x100 / 100u, 2, COL_SIMD);
    vga_draw_str (156, 304, ".", COL_SIMD);
    vga_draw_uint(168, 304, spd_x100 % 100u, 2, COL_SIMD);
    vga_draw_str (192, 304, "X", COL_SIMD);

    vga_draw_uint(132, 336, pred, 1, COL_WHITE);
    vga_draw_str (132, 368, use_simd ? "SIMD  " : "SCALAR", use_simd ? COL_SIMD : COL_SCALAR);
    vga_draw_uint(132, 400, spi_rx, 3, COL_WHITE);
    vga_draw_str (192, 400, "DONE:", COL_WHITE);
    vga_draw_uint(254, 400, spi_done, 1, COL_SIMD);
}

int main(void) {
    int32_t scalar_scores[N_OUT];
    int32_t simd_scores[N_OUT];

    // Copy default telemetry vector into DRAM SPI input buffer (0x1000_0100)
    for (uint32_t i = 0; i < N_IN; i++) {
        SPI_IN_BUF[i] = g_default_input[i];
    }

    // Boot-time Scalar vs mac4.s8 SIMD baseline benchmark
    uint32_t c0 = read_mcycle();
    uint32_t i0 = read_minstret();
    infer_scalar((const int8_t *)SPI_IN_BUF, scalar_scores);
    uint32_t scalar_cycles  = read_mcycle() - c0;
    uint32_t scalar_instret = read_minstret() - i0;

    c0 = read_mcycle();
    i0 = read_minstret();
    infer_simd((const int8_t *)SPI_IN_BUF, simd_scores);
    uint32_t simd_cycles  = read_mcycle() - c0;
    uint32_t simd_instret = read_minstret() - i0;

    uint32_t match_ok = 1u;
    for (uint32_t o = 0; o < N_OUT; o++) {
        if (scalar_scores[o] != simd_scores[o]) match_ok = 0u;
        BENCH_OUT[6 + o] = (uint32_t)simd_scores[o];
    }

    uint32_t pred = argmax4(simd_scores);
    BENCH_OUT[0]  = scalar_cycles;
    BENCH_OUT[1]  = simd_cycles;
    BENCH_OUT[2]  = scalar_instret;
    BENCH_OUT[3]  = simd_instret;
    BENCH_OUT[4]  = pred;
    BENCH_OUT[5]  = match_ok;
    BENCH_OUT[10] = 0x600DA144u;
    BENCH_OUT[11] = 0u; // Host SPI inference counter

    uint32_t speedup_x100 = (simd_cycles != 0u) ? ((scalar_cycles * 100u) / simd_cycles) : 0u;

    // Draw initial 640x480 VGA telemetry dashboard
    draw_vga_static_frame();
    update_vga_metrics(scalar_cycles, scalar_instret, simd_cycles, simd_instret,
                       pred, 1u, 0u, 0u);
    BENCH_OUT[12] = 0x56474131u; // "VGA1" init complete marker for fast sim checks

    uint32_t tick = 0;
    while (1) {
        uint32_t spi_stat = MMIO_SPI_STAT;
        uint32_t spi_req  = spi_stat & 0x1u;
        uint32_t spi_simd = (spi_stat >> 1) & 0x1u;
        uint32_t spi_done = (spi_stat >> 3) & 0x1u;
        uint32_t spi_rx   = (spi_stat >> 8) & 0xFFu;

        uint32_t sw       = MMIO_SW & 0xFFFFu;
        uint32_t use_simd = spi_req ? spi_simd : (sw & 0x1u);

        uint32_t cyc_start = read_mcycle();
        if (use_simd) {
            infer_simd((const int8_t *)SPI_IN_BUF, simd_scores);
        } else {
            infer_scalar((const int8_t *)SPI_IN_BUF, scalar_scores);
        }
        uint32_t active_cycles = read_mcycle() - cyc_start;

        if (spi_req) {
            const int32_t *active_scores = use_simd ? simd_scores : scalar_scores;
            pred = argmax4(active_scores);
            for (uint32_t o = 0; o < N_OUT; o++) {
                BENCH_OUT[6 + o] = (uint32_t)active_scores[o];
            }
            if (use_simd) simd_cycles = active_cycles;
            else          scalar_cycles = active_cycles;
            BENCH_OUT[0]  = scalar_cycles;
            BENCH_OUT[1]  = simd_cycles;
            BENCH_OUT[4]  = pred;
            BENCH_OUT[11] = BENCH_OUT[11] + 1u;
            MMIO_SPI_ACK  = 1u; // Asserts spi_done_irq (JA4) and clears spi_start_req
            spi_done      = 1u;
            MMIO_LED = (1u << (12u + (pred & 0x3u))) | ((tick >> 12 & 1u) << 11) |
                       (1u << 2) | (match_ok << 1) | use_simd;
            MMIO_SEG_HEX = (sw & 0x2u) ? to_bcd4(speedup_x100)
                         : to_bcd4((active_cycles <= 9999u) ? active_cycles : (active_cycles / 10u));
            update_vga_metrics(scalar_cycles, scalar_instret, simd_cycles, simd_instret,
                               pred, use_simd, spi_rx, spi_done);
        } else if ((tick & 0xFFu) == 0u) {
            update_vga_metrics(scalar_cycles, scalar_instret, simd_cycles, simd_instret,
                               pred, use_simd, spi_rx, spi_done);
        }

        uint32_t hb      = ((tick >> 12) & 0x1u) << 11;
        uint32_t cls_led = (1u << (12u + (pred & 0x3u)));
        MMIO_LED = cls_led | hb | ((spi_done & 1u) << 2) | (match_ok << 1) | use_simd;

        if (sw & 0x2u) {
            MMIO_SEG_HEX = to_bcd4(speedup_x100);
        } else if (active_cycles <= 9999u) {
            MMIO_SEG_HEX = to_bcd4(active_cycles);
        } else {
            MMIO_SEG_HEX = to_bcd4(active_cycles / 10u);
        }
        tick++;
    }

    return 0;
}
