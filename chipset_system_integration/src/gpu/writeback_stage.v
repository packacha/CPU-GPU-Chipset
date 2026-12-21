//============================================================================
// writeback_stage.v — Writeback stage (purely combinational MUX)
// Selects between ALU result and DMEM load data for register write-back
// Target: Verilog-2001 only (ISE 10.1)
//============================================================================
`timescale 1ns / 1ps
`include "gpu_params.vh"

module writeback_stage (
    // From EX/WB pipeline register
    input                       reg_write_in,
    input                       mem_read,
    input  [`REG_ADDR_W-1:0]    rd_in,
    input  [`DATA_WIDTH-1:0]    alu_result,

    // From DMEM (synchronous read, BRAM output register = EX/WB for loads)
    input  [`DATA_WIDTH-1:0]    mem_data,

    // To register file write port (in decode stage)
    output                      reg_write_out,
    output [`REG_ADDR_W-1:0]    rd_out,
    output [`DATA_WIDTH-1:0]    data_out
);

    // Pass through control signals
    assign reg_write_out = reg_write_in;
    assign rd_out        = rd_in;

    // MUX: load data or ALU result
    assign data_out = mem_read ? mem_data : alu_result;

endmodule
