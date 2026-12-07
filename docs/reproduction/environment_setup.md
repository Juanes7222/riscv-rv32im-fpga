# Measurement environment

> Archived environment for the recorded campaign. [Current reproduction workflow](report_generation.md)

## Hardware

| Item | Specification |
|---|---|
| FPGA | Intel Cyclone V 5CSEMA5F31C6 |
| Board | DE1-SoC |
| Processor clock | 50 MHz (PIN_AF14) |
| Timing constraint | 100 MHz (`create_clock -period 10.000`) |

## Tools

| Tool | Version |
|---|---|
| quartus | Version 25.1std.0 Build 1129 10/21/2025 SC Lite Edition |
| iverilog | Icarus Verilog version 12.0 (stable) () |
| riscv_gcc | riscv-none-elf-gcc (xPack GNU RISC-V Embedded GCC x86_64) 14.2.0 |
| python | Python 3.12.3 |
| cocotb | 2.0.1 |
| git | b7fa02edee2b69013cbf45a90b41956e408a298c |

## Repository state

- Commit `b7fa02edee2b69013cbf45a90b41956e408a298c`
- RTL and synthesis configuration fingerprint `aa620f5f9ab46c3772623baea8903bae1e20aea6f16f245b13037fc797ebfe4b`

## Setup

```bash
bash setup.sh
```

See the setup guide for Windows prerequisites, Quartus license acceptance, and updates.
[Getting started](../getting_started.md)
