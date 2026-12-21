// hazard_unit.v
// Stall-only hazard detection (no forwarding) for 6-stage pipeline
// Checks 4 stages for RAW hazards: EX1, EX2, EX3, WB
// Branch resolved in decode -> flush IF/ID only (1-cycle penalty).

`timescale 1ns / 1ps
`include "gpu_params.vh"

module hazard_unit (
    // Decode-stage source registers
    input  [`REG_ADDR_W-1:0]    de_rs1,
    input  [`REG_ADDR_W-1:0]    de_rs2,
    input  [`REG_ADDR_W-1:0]    de_rs3,
    input                       de_is_fma,

    // EX1 stage destination (from ID/EX register)
    input  [`REG_ADDR_W-1:0]    ex1_rd,
    input                       ex1_reg_write,

    // EX2 stage destination (from EX1/EX2 register)
    input  [`REG_ADDR_W-1:0]    ex2_rd,
    input                       ex2_reg_write,

    // EX3 stage destination (from EX2/EX3 register)
    input  [`REG_ADDR_W-1:0]    ex3_rd,
    input                       ex3_reg_write,

    // WB stage destination (from EX3/WB register)
    input  [`REG_ADDR_W-1:0]    wb_rd,
    input                       wb_reg_write,

    // Branch
    input                       branch_taken,

    // Outputs
    output                      stall,
    output                      flush
);

    // Data hazard detection — check all 4 downstream stages
    wire ex1_hazard = ex1_reg_write && (ex1_rd != `REG_ZERO) &&
                      ((ex1_rd == de_rs1) || (ex1_rd == de_rs2) ||
                       (de_is_fma && (ex1_rd == de_rs3)));

    wire ex2_hazard = ex2_reg_write && (ex2_rd != `REG_ZERO) &&
                      ((ex2_rd == de_rs1) || (ex2_rd == de_rs2) ||
                       (de_is_fma && (ex2_rd == de_rs3)));

    wire ex3_hazard = ex3_reg_write && (ex3_rd != `REG_ZERO) &&
                      ((ex3_rd == de_rs1) || (ex3_rd == de_rs2) ||
                       (de_is_fma && (ex3_rd == de_rs3)));

    wire wb_hazard = wb_reg_write && (wb_rd != `REG_ZERO) &&
                     ((wb_rd == de_rs1) || (wb_rd == de_rs2) ||
                      (de_is_fma && (wb_rd == de_rs3)));

    // Stall: data hazard (branch_taken already gated with !stall in decode)
    assign stall = (ex1_hazard || ex2_hazard || ex3_hazard || wb_hazard);

    // Branch taken -> flush IF/ID only (1-cycle penalty)
    // branch_taken from decode is already suppressed during stall
    assign flush = branch_taken;

endmodule
