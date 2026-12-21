`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: logic64
//
// Behavioral replacement for gate-level logic64.
// Functionally identical: AND, OR, XNOR of two 64-bit operands.
//
// This version lets XST optimize freely instead of instantiating
// 192 individual gate primitives.
//////////////////////////////////////////////////////////////////////////////////

module logic64 (
    input  [63:0] A,
    input  [63:0] B,
    output [63:0] AND_out,
    output [63:0] OR_out,
    output [63:0] XNOR_out
);

    assign AND_out  = A & B;
    assign OR_out   = A | B;
    assign XNOR_out = ~(A ^ B);

endmodule
