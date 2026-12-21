# vec_sub_i16.asm — Auto-translated from PTX
# Source: kernel.cu -> nvcc -ptx -> ptx_translator.py
# PTX compute op: sub.s16 -> SUB S16
# 2 input array(s) at DMEM[0..1], output at DMEM[2]
# 4 scalar PTX ops collapsed to 1 SIMD instruction (4 x 16-bit lanes)

    LD   R1, 0(R0)
    LD   R2, 1(R0)
    SUB  R3, R1, R2
    ST   R3, 2(R0)
    HALT
