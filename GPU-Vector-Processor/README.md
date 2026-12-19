# Lab 7 — GPU Coprocessor (Synthesis Build)

EE533 custom GPU for neural network inference, targeting the NetFPGA V2 board (Virtex-II Pro XC2VP50). This directory contains the synthesis-ready project tree that integrates the GPU core into the NF2.1 data path and produces a bitfile.

## Architecture

6-stage pipeline (Fetch / Decode / EX1 / EX2 / EX3 / Writeback) with stall-only hazard handling. Branches resolved in Decode (1-cycle penalty).

- 32-bit custom ISA, 15 opcodes (ADD, SUB, MUL, FMA, MAX, RELU, LD, ST, BLT, BGE, MOVI, ADDI, MOV, NOP, HALT)
- 16 x 64-bit register file (R0=zero, R13=threadID, R14=blockID, R15=blockDim)
- 4-lane SIMD ALU supporting Int16 and BFloat16 (2-cycle, aligned to 3-cycle FMA)
- 3-cycle pipelined BF16 FMA unit (multiply → shift+add → normalize)
- 1024-word IMEM (32-bit) and 1024-word DMEM (64-bit), both true dual-port
- Single-thread execution (thread_id=0, 4 elements processed per SIMD instruction)

## NetFPGA Integration

The GPU sits in the NF2.1 data path chain as a coprocessor:

```
input_arbiter -> output_port_lookup -> gpu_nf2_wrapper -> output_queues
```

`gpu_nf2_wrapper.v` bridges the GPU to the NF2.1 register ring. Packets pass through untouched via a FIFO; the host controls the GPU through register reads/writes.

Register map (base address `0x0200_4000`):

| Offset | Name | Access | Description |
|--------|------|--------|-------------|
| 0x000 | CTRL | W | bit[0] = gpu_reset (1=hold, 0=run) |
| 0x001 | STATUS | R | bit[0] = kernel_done |
| 0x400-0x7FF | IMEM | R/W | 1024 x 32-bit instruction words |
| 0x800-0xFFF | DMEM | R/W | 1024 x 64-bit data words (two 32-bit halves each) |

## Directory Layout

```
src/                 RTL modules (21 Verilog files)
include/             gpu_params.vh, gpu.xml, registers.v
synth/               ISE 10.1 build outputs (ngc, ncd, bitfile, reports)
programs/            Assembly source (.asm) and machine code (.hex)
  compiled/          Hex files produced by the toolchain
  translated/        Assembly auto-generated from PTX
kernels/             CUDA source (kernel.cu) and PTX output (kernel.ptx)
toolchain/           Python assembler, PTX parser, PTX-to-ASM translator
sw/                  Host-side utilities (Perl scripts for register access)
test/                NF2.1 hardware test scripts
lib/                 Auto-generated register definitions (C, Perl, Python)
```

## RTL Modules

| Module | Description |
|--------|-------------|
| `gpu_top.v` | Top-level: core + IMEM + DMEM + dual-port interfaces |
| `core_top.v` | Wires 6 pipeline stages together, halt detection |
| `program_counter.v` | PC with stall/branch/reset priority |
| `instruction_memory.v` | 1024x32 dual-port BRAM |
| `fetch_stage.v` | IF/ID valid tracking |
| `decode_stage.v` | Decoder + register file wrapper |
| `instruction_decoder.v` | Combinational instruction cracker |
| `register_file.v` | 16x64 FF-based, 3 read + 1 write port |
| `pipeline_reg_idex.v` | ID/EX1 pipeline register (stall/flush) |
| `execute_stage.v` | ALU + FMA dispatch, DMEM address calc |
| `pipeline_reg_ex.v` | EX1/EX2 and EX2/EX3 pipeline registers |
| `simd_alu.v` | 4-lane dispatch (int16 vs bf16) |
| `int16_alu.v` | Single-lane int16 operations |
| `bf16_alu.v` | Single-lane BFloat16 operations |
| `bf16_fma_unit.v` | Single-lane 3-cycle pipelined FMA |
| `pipeline_reg_exwb.v` | EX3/WB pipeline register |
| `writeback_stage.v` | Result MUX (ALU vs DMEM) |
| `hazard_unit.v` | Stall-only data hazard (checks EX1/EX2/EX3/WB) + branch flush |
| `data_memory.v` | 1024x64 dual-port BRAM |
| `gpu_nf2_wrapper.v` | NF2.1 register ring + FIFO passthrough |
| `user_data_path.v` | NF2.1 data path top (instantiates GPU wrapper) |

## Verified Kernels

Five kernels verified on hardware (nf5.usc.edu):

| Kernel | Operation | Data Type |
|--------|-----------|-----------|
| vec_add | C[i] = A[i] + B[i] | Int16 |
| vec_sub | C[i] = A[i] - B[i] | Int16 |
| bf16_mul | C[i] = A[i] * B[i] | BFloat16 |
| bf16_fma | D[i] = A[i] * B[i] + C[i] | BFloat16 |
| relu | C[i] = max(0, A[i]) | Int16 |

## Synthesis Results

Built with Xilinx ISE 10.1 (XST), target `xc2vp50-7-ff1152`.

| Resource | Used | Available | % |
|----------|------|-----------|---|
| Slices | 15,463 | 23,616 | 65% |
| Slice FFs | 15,091 | 47,232 | 31% |
| 4-input LUTs | 24,290 | 47,232 | 51% |
| RAMB16 | 95 | 232 | 40% |
| MULT18X18 | 12 | 232 | 5% |

Post-PAR minimum period: 14.1ns (70.9 MHz) against 8ns (125 MHz) target. The 6-stage pipeline brought timing down from 21.4ns (4-stage) by splitting the FMA exponent chain across three execute stages.

## Building

Synthesis runs on the NetFPGA build server. From the project root on the server:

```bash
make                           # generate registers + build sw tools
cd synth && make               # run XST -> ngdbuild -> map -> par -> bitgen
nf_download synth/nf2_top_par.bit   # program the board
```

## Running Tests on Hardware

The `sw/gpureg_Imem_Dmem_Initialize` Perl script handles everything: loading programs, writing test data, running the GPU, and verifying results.

```bash
# Run a single test
sw/gpureg_Imem_Dmem_Initialize test_vec_add

# Run all 6 tests
sw/gpureg_Imem_Dmem_Initialize test_all

# Manual control
sw/gpureg_Imem_Dmem_Initialize reset
sw/gpureg_Imem_Dmem_Initialize load vec_add
sw/gpureg_Imem_Dmem_Initialize dmem_wr 0 000A0014 001E0028
sw/gpureg_Imem_Dmem_Initialize run
sw/gpureg_Imem_Dmem_Initialize status
sw/gpureg_Imem_Dmem_Initialize dmem 0 4
```

## Toolchain

The Python toolchain compiles CUDA kernels down to GPU machine code:

```
kernel.cu  ->  nvcc  ->  kernel.ptx  ->  ptx_parser.py  ->  ptx_translator.py  ->  assembler.py  ->  .hex
```

Or assemble directly from hand-written assembly:

```bash
python toolchain/compile.py programs/vec_add_i16.asm -o programs/vec_add_i16.hex
```
