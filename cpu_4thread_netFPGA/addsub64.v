`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    09:19:09 02/12/2026 
// Design Name: 
// Module Name:    addsub64 
// Project Name: 
// Target Devices: 
// Tool versions: 
// Description: 
//
// Dependencies: 
//
// Revision: 
// Revision 0.01 - File Created
// Additional Comments: 
//
//////////////////////////////////////////////////////////////////////////////////
module addsub64 (
    input  [63:0] A,
    input  [63:0] B,
    input         sub_mode,      // 0=add, 1=sub
    output [63:0] S,
    output        carry_out
);
    wire [63:0] B_eff = B ^ {64{sub_mode}};      // invert B if subtract
    wire [64:0] sum   = {1'b0, A} + {1'b0, B_eff} + sub_mode;

    assign S        = sum[63:0];
    assign carry_out = sum[64];                  // for SUB this is ~borrow (ARM-style C)
endmodule
