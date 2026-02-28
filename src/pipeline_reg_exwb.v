//============================================================================
// pipeline_reg_exwb.v — EX/WB pipeline register
// Latches execute results for writeback stage
// No stall/flush — EX/WB always flows; stall only freezes IF/ID and ID/EX
// DMEM signals bypass this register (DMEM's output register = EX/WB for loads)
// Target: Verilog-2001 only (ISE 10.1)
//============================================================================
`timescale 1ns / 1ps
`include "gpu_params.vh"

module pipeline_reg_exwb (
    input                       clk,
    input                       rst,
    input                       stall,

    // Inputs from execute stage / ID/EX control passthrough
    input                       reg_write_in,
    input                       mem_read_in,
    input  [`REG_ADDR_W-1:0]    rd_in,
    input  [`DATA_WIDTH-1:0]    alu_result_in,
    input                       is_halt_in,

    // Outputs to writeback stage
    output reg                  reg_write_out,
    output reg                  mem_read_out,
    output reg [`REG_ADDR_W-1:0]  rd_out,
    output reg [`DATA_WIDTH-1:0]  alu_result_out,
    output reg                  is_halt_out
);

    always @(posedge clk) begin
        if (rst) begin
            reg_write_out  <= 1'b0;
            mem_read_out   <= 1'b0;
            rd_out         <= {`REG_ADDR_W{1'b0}};
            alu_result_out <= {`DATA_WIDTH{1'b0}};
            is_halt_out    <= 1'b0;
        end else if (!stall) begin
            reg_write_out  <= reg_write_in;
            mem_read_out   <= mem_read_in;
            rd_out         <= rd_in;
            alu_result_out <= alu_result_in;
            is_halt_out    <= is_halt_in;
        end
        // On stall: hold current values (implicit)
    end

endmodule
