#include <stdint.h>

#define MMIO_LED     (*(volatile uint32_t *)0x20000000u)
#define MMIO_SEG_HEX (*(volatile uint32_t *)0x20000004u)
#define MMIO_SW      (*(volatile uint32_t *)0x20000008u)
#define BENCH_OUT    ((volatile uint32_t *)0x10000000u)

// Custom RISC-V CUSTOM-0 (0x0B) AI-SIMD instruction:
// mac4.s8 rd, rs1, rs2 -> rd = rd + a0*b0 + a1*b1 + a2*b2 + a3*b3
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

// Deterministic INT8 quantized weights & input telemetry vector (.rodata in IRAM Port B)
// Generated analytically with bounded INT8 values [-64, 63] to prevent overflow.
static const int8_t __attribute__((aligned(4))) g_input[N_IN] = {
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

int main(void) {
    int32_t scalar_scores[N_OUT];
    int32_t simd_scores[N_OUT];

    // Measure both Scalar RV32IM and Custom mac4.s8 SIMD baselines at boot
    uint32_t c0 = read_mcycle();
    uint32_t i0 = read_minstret();
    infer_scalar(g_input, scalar_scores);
    uint32_t scalar_cycles  = read_mcycle() - c0;
    uint32_t scalar_instret = read_minstret() - i0;

    c0 = read_mcycle();
    i0 = read_minstret();
    infer_simd(g_input, simd_scores);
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
    BENCH_OUT[10] = 0x600DA133u;

    uint32_t speedup_x100 = (simd_cycles != 0u) ? ((scalar_cycles * 100u) / simd_cycles) : 0u;
    uint32_t tick = 0;

    while (1) {
        uint32_t sw = MMIO_SW & 0xFFFFu;
        uint32_t use_simd = sw & 0x1u;

        uint32_t cyc_start = read_mcycle();
        if (use_simd) {
            infer_simd(g_input, simd_scores);
        } else {
            infer_scalar(g_input, scalar_scores);
        }
        uint32_t active_cycles = read_mcycle() - cyc_start;

        uint32_t hb = ((tick >> 12) & 0x1u) << 11;
        uint32_t cls_led = (1u << (12u + (pred & 0x3u)));
        MMIO_LED = cls_led | hb | (match_ok << 1) | use_simd;

        if (sw & 0x2u) {
            // SW1=1: show speedup x100 in decimal (e.g. 0485 = 4.85x)
            MMIO_SEG_HEX = to_bcd4(speedup_x100);
        } else if (active_cycles <= 9999u) {
            // Show active inference cycles directly in decimal on 4-digit 7-seg
            MMIO_SEG_HEX = to_bcd4(active_cycles);
        } else {
            // Show active_cycles / 10 in decimal if > 9999
            MMIO_SEG_HEX = to_bcd4(active_cycles / 10u);
        }

        tick++;
    }

    return 0;
}
