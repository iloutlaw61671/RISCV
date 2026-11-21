/* File: led_pattern.c
 * Custom LED patterns for HaDes-V on Basys3.
 *
 * Switch SW0 down: "Knight Rider" light bouncing left and right
 * Switch SW0 up:   bar that fills up from the right, then empties again
 *
 * The 7-segment display shows "FHJ".
 * Timing uses the hardware timer (mtime), so the speed does not depend
 * on how fast the CPU executes instructions.
 */

#include <stdint.h>

#include "peripherals.h"
#include "helperfunctions.h"

#define STEP_MS 80   // time between two LED steps, in milliseconds

// 7-segment letter patterns. One byte for each digit, one bit for each segment:
// bit 0 = a (top), 1 = b (top right), 2 = c (bottom right), 3 = d (bottom),
// 4 = e (bottom left), 5 = f (top left), 6 = g (middle), 7 = decimal point.
#define SEG_F      0x71   // segments a, e, f, g
#define SEG_H      0x76   // segments b, c, e, f, g
#define SEG_J      0x1E   // segments b, c, d, e
#define SEG_BLANK  0x00   // all off

// Byte 3 = leftmost digit, byte 0 = rightmost digit -> shows "FHJ "
#define TEXT_FHJ   ((SEG_F << 24) | (SEG_H << 16) | (SEG_J << 8) | SEG_BLANK)

// Wait for the given number of milliseconds using the timer counter.
// The timer adds 1 to mtime every clock cycle. The status register
// tells us how many nanoseconds one cycle takes (20 ns at 50 MHz).
void delay_ms(uint32_t ms) {
    uint32_t ns_per_cycle  = *TIMER_STATUS_ADDRESS & 0xFF;
    uint32_t cycles_per_ms = 1000000 / ns_per_cycle;
    uint32_t wait_cycles   = ms * cycles_per_ms;
    uint32_t start         = *TIMER_MTIME_ADDRESS;

    // Unsigned subtraction keeps working even when mtime wraps around
    while ((uint32_t)(*TIMER_MTIME_ADDRESS - start) < wait_cycles) {
        // just wait
    }
}

void main() {
    // Local variables only: the startup code does not clear global
    // variables, so locals with explicit start values are safer.
    uint16_t knight    = 1;   // position of the bouncing light
    int      direction = 1;   // 1 = moving left, 0 = moving right
    uint16_t bar       = 0;   // current fill state of the bar
    int      filling   = 1;   // 1 = bar growing, 0 = bar shrinking

    // Write the text once. The display hardware keeps showing it.
    *SEGMENTS_ADDRESS = TEXT_FHJ;

    while (1) {
        uint16_t switches = *SWITCHES_ADDRESS;

        if ((switches & 1) == 0) {
            // ---------------- Pattern 1: Knight Rider ----------------
            *LEDS_ADDRESS = knight;

            if (direction == 1) {
                knight = knight << 1;
                if (knight == 0x8000) { direction = 0; }   // reached LED 15
            } else {
                knight = knight >> 1;
                if (knight == 0x0001) { direction = 1; }   // reached LED 0
            }
        } else {
            // ---------------- Pattern 2: filling bar -----------------
            *LEDS_ADDRESS = bar;

            if (filling == 1) {
                bar = (bar << 1) | 1;                      // add one LED on the left
                if (bar == 0xFFFF) { filling = 0; }        // all 16 on
            } else {
                bar = bar >> 1;                            // remove the leftmost LED
                if (bar == 0x0000) { filling = 1; }        // all off
            }
        }

        delay_ms(STEP_MS);
    }
}