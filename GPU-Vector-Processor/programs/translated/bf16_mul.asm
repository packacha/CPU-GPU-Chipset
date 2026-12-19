# bf16_mul.asm — Auto-translated from PTX
# Source: kernel.cu -> nvcc -ptx -> ptx_translator.py
# PTX compute op: fma.rn.bf16 -> MUL BF16
# 2 input array(s) at DMEM[0..1], output at DMEM[2]
# 4 scalar PTX ops collapsed to 1 SIMD instruction (4 x 16-bit lanes)

    LD   R1, 0(R0)
    LD   R2, 1(R0)
    MUL  R3, R1, R2, BF16
    ST   R3, 2(R0)
    HALT
