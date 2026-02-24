`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    09:30:32 02/12/2026 
// Design Name: 
// Module Name:    logic64 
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
module logic64 (
    input [63:0] A, 
    input [63:0] B, 
    output [63:0] AND_out, 
    output [63:0] OR_out, 
    output [63:0] XNOR_out
);
    assign AND_out  = A & B;
    assign OR_out   = A | B;
    assign XNOR_out = ~(A ^ B);
endmodule
