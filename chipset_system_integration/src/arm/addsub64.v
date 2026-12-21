`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: addsub64
//
// Behavioral replacement for structural addsub64.
// Functionally identical: S = A + B_eff + sub_mode
//   where B_eff = B ^ {64{sub_mode}}
//   (i.e., A + B when sub_mode=0, A - B when sub_mode=1)
//
// overflow output = carry-out from bit 63 (same as structural version)
//
// This version lets XST infer dedicated FPGA carry chains instead of
// consuming LUTs for 64 structural full_adder instances.
//////////////////////////////////////////////////////////////////////////////////

module addsub64 (
    input  [63:0] A,
    input  [63:0] B,
    input         sub_mode,      // 0 = Add, 1 = Subtract
    output [63:0] S,
    output        overflow
);

    wire [63:0] B_eff = B ^ {64{sub_mode}};  // same XOR inversion as structural
    wire [64:0] sum   = {1'b0, A} + {1'b0, B_eff} + {64'd0, sub_mode};

    assign S        = sum[63:0];
    assign overflow = sum[64];    // carry-out from MSB, same as structural Cout

endmodule
