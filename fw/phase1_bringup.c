#include <stdint.h>

#define DRAM_SCRATCH ((volatile uint32_t *)0x10000000u)
#define MMIO_LED     (*(volatile uint32_t *)0x20000000u)
#define MMIO_SEG_HEX (*(volatile uint32_t *)0x20000004u)
#define MMIO_SW      (*(volatile uint32_t *)0x20000008u)

static uint32_t dram_self_test(void) {
    DRAM_SCRATCH[0] = 0xA5A55A5Au;
    DRAM_SCRATCH[1] = 0x12345678u;
    if (DRAM_SCRATCH[0] != 0xA5A55A5Au) return 0u;
    if (DRAM_SCRATCH[1] != 0x12345678u) return 0u;
    return 1u;
}

int main(void) {
    uint32_t dram_ok = dram_self_test();
    uint32_t tick = 0;

    while (1) {
        uint32_t sw = MMIO_SW & 0xFFFFu;

        if (sw & 0x8000u) {
            /* SW15=1: echo switches directly to LEDs & 7-segment display */
            MMIO_LED     = sw;
            MMIO_SEG_HEX = sw;
        } else if (sw & 0x4000u) {
            /* SW14=1: display DRAM BRAM self-test status (0xACE1 = pass, 0xDEAD = fail) */
            MMIO_LED     = sw | (dram_ok ? 0x0001u : 0x0000u);
            MMIO_SEG_HEX = dram_ok ? 0xACE1u : 0xDEADu;
        } else {
            /* Default: free-running visible counter on 7-seg + switch/status LEDs */
            uint32_t cnt = (tick >> 18) & 0xFFFFu;
            uint32_t hb  = ((tick >> 21) & 0x1u) << 15;
            MMIO_LED     = (sw & 0x7FFEu) | hb | dram_ok;
            MMIO_SEG_HEX = cnt;
        }

        tick++;
    }

    return 0;
}
