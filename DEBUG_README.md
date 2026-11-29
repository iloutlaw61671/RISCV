# Debugger

With the debugger you can halt the CPU, step one instruction at a
time, and stop at up to 4 breakpoints. You control it over the UART from
a serial terminal on your PC.


## Setup

1. Load the bitstream onto the Basys3 and load your program as usual.
2. Open a serial terminal on the board's USB port:
   - 115200 baud, 8 data bits, no parity, 1 stop bit (8N1)
   - Linux: `screen /dev/ttyUSB1 115200`, or use PuTTY or minicom
3. Switch **SW15 on**. This is debug mode.

In debug mode:
- The UART belongs to the debugger. Your program cannot send or
  receive anything over the UART.
- **LED15** is on while the CPU is halted.

Switch SW15 off to leave debug mode. The CPU runs normally again and
all breakpoints are deleted.


## Commands

Type one letter. You don't need to press Enter, except after `b` and `d`.

| Command      | What it does                                         |
|--------------|------------------------------------------------------|
| `h`          | **Halt**: stop the CPU                               |
| `s`          | **Step**: run one instruction, then stop again. Also prints all 32 registers |
| `c`          | **Continue**: run normally again                     |
| `b400b0` + Enter | **Breakpoint**: stop when the CPU reaches address `0x400b0` (up to 4) |
| `d400b0` + Enter | **Delete** the breakpoint at `0x400b0`           |
| `d` + Enter  | **Delete all** breakpoints                           |
| `p`          | **Print** the PC                                     |
| `r`          | **Registers**: print all 32 registers                |

Notes:
- `s`, `c` and `r` only work while the CPU is halted.
- Up to 4 breakpoints. A 5th one is refused with `FULL`: delete
  one first.
- Addresses are in hex, 1 to 8 digits, without `0x`. A typing
  mistake (any other character) cancels the command. Just type it
  again.
- `b`, `d` and `p` work at any time, halted or running (but not
  while the 32 register lines are still being sent).


## Answers

Every answer is one line: a word and a hex number.

| Answer          | Meaning                                              |
|-----------------|------------------------------------------------------|
| `HALT 000400B0` | Halted. The next instruction is at `0x400B0`.        |
| `STEP 000400B4` | One instruction ran. The next one is at `0x400B4`.   |
| `BRK  00040108` | Breakpoint reached. `0x40108` has **not** run yet.   |
| `RUN  000400B4` | Running again, starting at `0x400B4`.                |
| `SET  00040108` | Breakpoint set at `0x40108`.                         |
| `FULL 00040108` | Not set: all 4 breakpoints are in use.               |
| `DEL  00040108` | Breakpoint at `0x40108` deleted.                     |
| `NONE 00040108` | Not deleted: there is no breakpoint at `0x40108`.    |
| `CLR  00000000` | All breakpoints deleted.                             |
| `PC   000400B4` | The PC of the next instruction.                      |

The PC in an answer is always the **next** instruction, the one
that has not run yet. It's the same as in GDB: when it stops, it
shows the line that is about to run.

`SET`, `FULL`, `DEL` and `NONE` are different: their number is the
breakpoint address you typed, not the PC.

### Register lines

After every `STEP` line, and after `r`, 32 more lines follow, one
per register from `x0` to `x31`:

```
x0   00000000
x1   0000002A
x2   00041FF0
...
x31  00000000
```

The values are the ones at the PC that was just shown: every
instruction before it has finished, the next one has not run yet.

Register names in your disassembly (ABI names) and their numbers:

| ABI name | x-number | | ABI name | x-number |
|----------|----------|-|----------|----------|
| `zero`   | `x0`     | | `a0`-`a1` | `x10`-`x11` |
| `ra`     | `x1`     | | `a2`-`a7` | `x12`-`x17` |
| `sp`     | `x2`     | | `s2`-`s11` | `x18`-`x27` |
| `gp`     | `x3`     | | `t3`-`t6` | `x28`-`x31` |
| `tp`     | `x4`     | | | |
| `t0`-`t2` | `x5`-`x7` | | | |
| `s0` (`fp`) | `x8`  | | | |
| `s1`     | `x9`     | | | |


## Example session

```
h                   you: halt
HALT 00040084       CPU stopped, next instruction at 0x40084
s                   you: step
STEP 00040088
x0   00000000       ...followed by all 32 registers
x1   00040010
...
x31  00000000
r                   you: print the registers again
x0   00000000
...
b400c0 + Enter      you: breakpoint at 0x400c0
SET  000400C0
c                   you: continue
RUN  00040088
BRK  000400C0       CPU stopped at the breakpoint
s                   you: step over the breakpoint instruction
STEP 000400C4       (+ the 32 register lines)
d400c0 + Enter      you: delete the breakpoint
DEL  000400C0
c                   you: continue
RUN  000400C4
```


## How to find an address for a breakpoint

The build writes a disassembly file next to your program. It shows
every instruction with its address:

- C programs: `build/test/c/<name>/out.dis`
- Assembly programs: `build/test/asm/<name>/init.dis`

Look for the function or instruction you want, for example:

```
000400c0 <main>:
   400c0:  ff010113   addi sp,sp,-16
```

Then type `b400c0` and press Enter.

Programs start at address `0x40000`.


## How it works (short)

The debugger sits on the fetch bus between the CPU and the RAM,
like a door:

- door open: instructions come in, and the CPU runs
- door closed: no new instructions, so the CPU waits

Halt closes the door. Step opens it for one clock cycle. A
breakpoint closes it when the CPU wants to fetch one of the
breakpoint addresses.
Before answering, the debugger waits until the instructions still
inside the CPU have finished. That way the PC in the answer is
correct.

The CPU itself has no debug logic.

Files:
- `rtl/debug_unit.sv`: the door and the states (halt, step, breakpoint)
- `rtl/debug_uart.sv`: reads your commands and sends the answers
- `rtl/mcu.sv`: connects them (SW15, LED15, the UART switch)
- `test/sv/test_debugger.sv`: simulation test (`make test/sv/test_debugger`)


## Limits

- 4 breakpoints at most.
- No viewing of registers or memory.
- While halted, interrupts still become pending, and the CPU takes
  them after you continue.
- In debug mode the program cannot use the UART.
- The reset button (center) also resets the debugger and deletes all
  breakpoints.
