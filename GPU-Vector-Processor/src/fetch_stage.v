//============================================================================
// fetch_stage.v — IF/ID pipeline metadata register (PC + valid)
// The instruction word comes directly from IMEM's synchronous output
// register (BRAM). This module only tracks the corresponding PC value
// and validity flag for flush/stall control.
//============================================================================
`timescale 1ns / 1ps
`include "gpu_params.vh"

module fetch_stage (
    input                        clk,
    input                        rst,
    input                        stall,
    input                        flush,

    // From PC
    input  [`PC_WIDTH-1:0]       pc_in,

    // To decode stage
    output reg [`PC_WIDTH-1:0]    pc_out,
    output reg                    valid_out
);

    // Priority: (rst | flush) > stall > latch
    always @(posedge clk) begin
        if (rst || flush) begin
            pc_out    <= {`PC_WIDTH{1'b0}};
            valid_out <= 1'b0;
        end else if (!stall) begin
            pc_out    <= pc_in;
            valid_out <= 1'b1;
        end
        // If stall: hold current values (implicit latch on regs)
    end

endmodule
