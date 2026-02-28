//============================================================================
// hazard_unit.v — Stall-only hazard detection (no forwarding)
// Stall conditions:
//   1. EX dest matches DE rs1 or rs2 (1-cycle-ago write not yet in WB)
//   2. WB dest matches DE rs1 or rs2 (write happening this cycle, but
//      register file read gets stale data)
// R0 is hardwired zero — never a real destination, skip it.
// Branch taken → flush IF/ID and ID/EX.
// Target: Verilog-2001 only (ISE 10.1)
//============================================================================
`timescale 1ns / 1ps
`include "gpu_params.vh"

module hazard_unit (
    // Decode-stage source registers
    input  [`REG_ADDR_W-1:0]    de_rs1,
    input  [`REG_ADDR_W-1:0]    de_rs2,
    input  [`REG_ADDR_W-1:0]    de_rs3,
    input                       de_is_fma,

    // Execute-stage destination
    input  [`REG_ADDR_W-1:0]    ex_rd,
    input                       ex_reg_write,
    input                       ex_mem_read,     // reserved for load-use

    // Writeback-stage destination
    input  [`REG_ADDR_W-1:0]    wb_rd,
    input                       wb_reg_write,

    // Branch
    input                       branch_taken,

    // FMA busy — execute stage needs extra cycle
    input                       ex_busy,

    // Outputs
    output                      stall,
    output                      flush
);

    //------------------------------------------------------------------------
    // Data hazard detection
    //------------------------------------------------------------------------
    wire ex_hazard = ex_reg_write && (ex_rd != `REG_ZERO) &&
                     ((ex_rd == de_rs1) || (ex_rd == de_rs2) ||
                      (de_is_fma && (ex_rd == de_rs3)));

    wire wb_hazard = wb_reg_write && (wb_rd != `REG_ZERO) &&
                     ((wb_rd == de_rs1) || (wb_rd == de_rs2) ||
                      (de_is_fma && (wb_rd == de_rs3)));

    //------------------------------------------------------------------------
    // Stall: data hazard, suppressed when branch flushes everything
    //------------------------------------------------------------------------
    assign stall = ((ex_hazard || wb_hazard || ex_busy) && !branch_taken);

    //------------------------------------------------------------------------
    // Flush: branch taken kills instructions in IF/ID and ID/EX
    //------------------------------------------------------------------------
    assign flush = branch_taken;

endmodule
