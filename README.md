# CPU–GPU Chipset on NetFPGA

A network-processor chip on a Virtex-II Pro NetFPGA board: a **4-thread ARM-style CPU** and a **SIMD GPU coprocessor**, connected through a packet-buffering FIFO and a DMA engine in the board's live packet datapath, with a **pattern-matching IDS** stage in front. These are the building blocks of **NICE (Network Inline Classification Engine)**, which runs a neural-network intrusion classifier on packets as they pass through.

*USC EE533 (Network Processor Design), Spring 2026 · team project*

![NICE system architecture](docs/chipset_system.drawio.svg)

## Results at a glance

| | Result |
|---|---|
| **Integrated CPU + GPU + FIFO + DMA** | **Meets 125 MHz after place-and-route** (8 ns, 0 setup/hold errors); 65% LUTs, 44% flip-flops, 108 BRAMs |
| **BCAST instruction (NICE)** | **3.28× faster inference**: 2,402 → 732 cycles (on-chip cycle counter, identical over 5/5 board runs) |
| **Live classification (NICE)** | 500 packets on the board: 82.2% accuracy, 88.0% attack recall, ~7 ms per packet |
| **Full benchmark (NICE)** | NSL-KDD KDDTest+, 22,544 samples: 82.4% accuracy, 0.848 attack F1 |
| **Measured power (NICE)** | 2.67 W total (Xilinx XPower) |
| **4-thread CPU alone** | 54% of slices, 29 BRAMs, ~119 MHz synthesis estimate; C programs run on the board |

## Repository layout

| Folder | What it is |
|---|---|
| [`CPU-and-ethernet-datapath/`](CPU-and-ethernet-datapath) | 4-thread CPU in the NetFPGA packet datapath, plus host scripts and test programs |
| [`GPU-Vector-Processor/`](GPU-Vector-Processor) | SIMD GPU coprocessor (BF16/INT16) with its CUDA → PTX → assembly toolchain |
| [`chipset_system_integration/`](chipset_system_integration) | CPU + GPU + convertible FIFO + DMA engine integrated into one NetFPGA design |
| [`IDS_section/`](IDS_section) | Pattern-matching IDS that drops matching packets ahead of the CPU |
| `docs/` | Block diagrams |

---

## 1. Chipset integration (`chipset_system_integration/`)

This combines the CPU and GPU into one design that sits in the NetFPGA datapath:

`input_arbiter → output_port_lookup → [chipset wrapper] → output_queues`

- **Convertible FIFO:** holds one packet in a 256 × 72 dual-port BRAM. It has three modes. In *FIFO* mode it passes packets through. In *CPU* mode the CPU's MEM stage reads and edits the buffered packet directly. In *GPU* mode the packet data is handed to the GPU. It finds packet boundaries from the NetFPGA module header.
- **DMA engine:** copies 64-bit words between the FIFO BRAM and GPU DMEM in either direction. It is set up by address, length and direction registers.
- **Control:** the host drives everything through the PCI register ring. Software (`sw/lab8reg`) handles reset, mode select, drain, loading and starting the CPU and GPU, DMA transfers and readback.
- **Timing:** meets the 125 MHz NetFPGA core clock after place-and-route.

In the final NICE design, the CPU acts as orchestrator: it polls FIFO status, starts the DMA and releases the GPU. The GPU classifies the packet's flow features and returns a PASS or BLOCK verdict.

## 2. 4-thread multithreaded CPU (`CPU-and-ethernet-datapath/`)

![4-thread CPU pipeline](docs/chipset_cpu_4thread.drawio.svg)

A 5-stage pipelined CPU running a subset of the ARM ISA, with **4 hardware threads and fine-grained (round-robin) interleaving**.

- **Multithreading:** a 2-bit thread counter issues from a different thread every cycle. Each thread has its own PC, 16 registers (in one 64-entry register file indexed by `{thread_id, reg}`) and its own N/Z/C/V flags. `thread_id` travels with each instruction through every pipeline register.
- **No branch flush:** a thread is fetched only every 4 cycles, so its branch has resolved before its next fetch.
- **Datapath:** ARM decode (condition codes, data processing, LDR/STR), barrel shifter, and a structural 64-bit ALU built down from full adders. IMEM is 512 × 32 and DMEM 256 × 64, both dual-port BRAM.
- **NetFPGA integration:** the CPU sits on the 64-bit packet bus in `user_data_path.v`, after the IDS stage.
- **Debug and control:** a register block on the PCI register ring starts, stops and resets the CPU, programs and reads back IMEM/DMEM, and reads a **logic analyzer** BRAM that records every write-back.

**Results** (Xilinx ISE 10.1, xc2vp50-7)

| Metric | Value |
|---|---|
| Slices / flip-flops / 4-input LUTs | 12,772 (54%) / 10,600 (22%) / 19,076 (40%) |
| Block RAMs | 29 (12%) |
| Synthesis timing estimate | 8.39 ns (~119 MHz) |
| On-board test | Bubble sort compiled from C to ARM machine code, loaded over the register ring, and checked by reading DMEM back |

## 3. GPU coprocessor (`GPU-Vector-Processor/`)

![GPU pipeline](docs/chipset_gpu.drawio.svg)

- 6-stage pipeline (Fetch, Decode, EX1–EX3, Writeback) with a custom 32-bit ISA
- 4-lane SIMD ALU for Int16 and BFloat16, plus a 3-cycle pipelined BF16 fused multiply-add
- CUDA kernel → PTX → custom assembly → hex, through a Python PTX translator and assembler
- Kernels verified on the board: vector add/subtract, BF16 multiply, BF16 FMA, ReLU

**BCAST (added for NICE):** a cross-lane instruction that copies one lane to all four (`Rd = {Rs[k] ×4}`). Each layer's output can then feed all 4 neurons of the next layer in parallel. This raises SIMD utilization from 25% to 100%, makes the weights in DMEM 3.5× smaller, and gave the 3.28× speedup above.

See [`GPU-Vector-Processor/README.md`](GPU-Vector-Processor/README.md) for the ISA, register map and build steps.

## 4. IDS stage (`IDS_section/`)

A pattern-matching intrusion-detection stage that sits in the datapath ahead of the CPU:

`output_port_lookup → IDS → CPU → output_queues`

- Matches a 7-byte pattern, with a per-byte mask, against packet data as it streams through
- **Drops matching packets** and counts the matches
- Pattern, mask and command are host-writable registers at 0x2000340–0x2000348, and the match count is readable at 0x200034C, next to the CPU's block at 0x2000300
- Self-checking behavioral testbench included (`ids_tb_selfcheck_beh.v`)

<!-- TODO: once the IDS + CPU build is synthesized and tested on the board, add its utilization / timing here -->

## Running on NetFPGA

**CPU only** (`CPU-and-ethernet-datapath/`), on the NetFPGA host:
```bash
nf_download nf2_top_par.bit   # program the board
./reset_cpu                   # reset the CPU and clear DMEM
./sort_program                # load the bubble-sort program into IMEM/DMEM and start it
./read_mem                    # dump DMEM to report_dmem.txt to check the sorted result
./read_LA                     # read the logic analyzer's write-back history
```

**Integrated chipset** (`chipset_system_integration/`):
```bash
cd chipset_system_integration/synth && make     # build with ISE 10.1
./sw/lab8reg status                             # FIFO / CPU / GPU status
./sw/lab8reg cpu_test                           # load and run a CPU test
./sw/lab8reg gpu_test                           # load and run a GPU kernel
./sw/lab8reg dma_fifo_to_gpu                    # move a buffered packet into GPU DMEM
```

## My contribution

<!-- TODO: confirm names and wording -->
Ownership was shared across the team, but these parts are mine:
- **4-thread CPU** (`cpu_4thread_netFPGA/`): thread interleaving, per-thread registers and flags, NetFPGA datapath integration, the host register interface and logic analyzer, and the Perl scripts that load and run programs on the board
- **IDS + CPU datapath integration**: placing the IDS stage ahead of the CPU and giving it its own register block

Team: the GPU coprocessor, its toolchain and the Lab 8 chipset integration were led by Zilin. NICE final-project team: Guillermo Coronado, Parker Chang, Yung-Ching Chang, Daniel Carrascoza, Nicholas Murillo, Zilin Zhao.

## What I'd improve

- **Skip idle or halted threads**, so a single program isn't limited to one instruction every 4 cycles. This needs forwarding and hazard logic that the round-robin scheme currently avoids.
- **Have the CPU inspect packet headers itself**, instead of passing packets through, so it can make simple forwarding decisions without the GPU.
- **Close the standalone CPU build at 125 MHz after place-and-route**, not just in the synthesis estimate.
- **Better file and workflow organization**, this was my first large scale project from scratch. Looking back this project is very messy, especially as I wasn't used to github or version control. 