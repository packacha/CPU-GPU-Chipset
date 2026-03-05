# relu_i16.asm — Auto-translated from PTX
# Source: kernel.cu -> nvcc -ptx -> ptx_translator.py
# PTX compute op: max.s16 -> RELU S16
# 1 input array(s) at DMEM[0..0], output at DMEM[1]
# 4 scalar PTX ops collapsed to 1 SIMD instruction (4 x 16-bit lanes)

    LD   R1, 0(R0)
    RELU R2, R1
    ST   R2, 1(R0)
    HALT
