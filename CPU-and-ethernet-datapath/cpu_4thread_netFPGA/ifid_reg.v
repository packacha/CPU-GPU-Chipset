`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: ifid_reg (IF/ID Pipeline Register) ? Quad-Thread
//
// Changes from single-thread:
//   - Added 2-bit thread_id pass-through
//   - Flush is retained for reset but branch flush is no longer triggered
//     (multithreading eliminates same-thread back-to-back hazards)
//////////////////////////////////////////////////////////////////////////////////
module ifid_reg(
    input clk,
    input rst,
    input flush,
	 input start_stop,

    input  [31:0] i_inst,
    output reg [31:0] o_inst,

    input  [10:0] i_pc,
    output reg [10:0] o_pc,

    // Thread ID tag
    input  [1:0] i_thread_id,
    output reg [1:0] o_thread_id
);

always @(posedge clk) begin
    if (rst) begin
        o_inst      <= 32'b0;
        o_pc        <= 11'd0;
        o_thread_id <= 2'd0;
    end
    else if (flush) begin
        o_inst      <= 32'b0;
        o_pc        <= 11'd0;
        o_thread_id <= 2'd0;
    end
    else if (start_stop)begin
        o_inst      <= i_inst;
        o_pc        <= i_pc;
        o_thread_id <= i_thread_id;
    end
end

endmodule
