# bf16_fma.asm — Auto-translated from PTX
# Source: kernel.cu -> nvcc -ptx -> ptx_translator.py
# PTX compute op: fma.rn.bf16 -> FMA BF16
# 3 input array(s) at DMEM[0..2], output at DMEM[3]
# 4 scalar PTX ops collapsed to 1 SIMD instruction (4 x 16-bit lanes)

    LD   R1, 0(R0)
    LD   R2, 1(R0)
    LD   R3, 2(R0)
    FMA  R4, R1, R2, R3
    ST   R4, 3(R0)
    HALT
