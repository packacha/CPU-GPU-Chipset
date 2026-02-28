//============================================================================
// execute_stage.v — Execute stage top
// Routes instructions into: SIMD ALU | FMA (2-cycle pipelined) | LD/ST path
// Also handles branch comparison and target calculation
// FMA takes 2 cycles; ex_busy signals stall during first cycle
// Target: Verilog-2001 only (ISE 10.1)
//============================================================================
`timescale 1ns / 1ps
`include "gpu_params.vh"

module execute_stage (
    input                       clk,
    input                       rst,

    // Control signals from ID/EX
    input  [3:0]                alu_op,
    input                       is_fma,
    input  [1:0]                branch_type,
    input                       use_imm,
    input  [2:0]                dtype,
    input                       mem_write,

    // Data from ID/EX
    input  [`DATA_WIDTH-1:0]    rs1_data,
    input  [`DATA_WIDTH-1:0]    rs2_data,
    input  [`DATA_WIDTH-1:0]    rs3_data,
    input  [`DATA_WIDTH-1:0]    imm_ext,
    input  [`PC_WIDTH-1:0]      pc_in,

    // ALU result output
    output [`DATA_WIDTH-1:0]    result,

    // Branch signals
    output                      branch_taken,
    output [`PC_WIDTH-1:0]      branch_target,

    // Data memory interface (bypasses EX/WB register — goes directly to DMEM)
    output [`DMEM_ADDR_W-1:0]   dmem_addr,
    output [`DATA_WIDTH-1:0]    dmem_wr_data,
    output                      dmem_wr_en,

    // FMA busy — stalls pipeline for 1 extra cycle
    output                      ex_busy
);

    //------------------------------------------------------------------------
    // FMA cycle tracking: FMA takes 2 cycles (stage 1 + stage 2)
    // fma_cycle2 goes high on the second cycle of FMA execution
    //------------------------------------------------------------------------
    reg fma_cycle2;
    always @(posedge clk) begin
        if (rst)
            fma_cycle2 <= 1'b0;
        else if (is_fma && !fma_cycle2)
            fma_cycle2 <= 1'b1;   // Was stage 1, next is stage 2
        else
            fma_cycle2 <= 1'b0;   // Reset after stage 2 or non-FMA
    end

    // Pipeline is busy during FMA stage 1 (first cycle)
    assign ex_busy = is_fma && !fma_cycle2;

    //------------------------------------------------------------------------
    // Operand B MUX: immediate or register (for ALU operand only)
    //------------------------------------------------------------------------
    wire [`DATA_WIDTH-1:0] op_b = use_imm ? imm_ext : rs2_data;

    //------------------------------------------------------------------------
    // SIMD ALU (4-lane int16, BF16 placeholder)
    //------------------------------------------------------------------------
    wire [`DATA_WIDTH-1:0] simd_result;

    simd_alu u_simd_alu (
        .alu_op    (alu_op),
        .dtype     (dtype),
        .operand_a (rs1_data),
        .operand_b (op_b),
        .result    (simd_result)
    );

    //------------------------------------------------------------------------
    // 4-lane BF16 FMA (A×B+C, fused single-rounding, 2-cycle pipeline)
    //------------------------------------------------------------------------
    wire [15:0] fma_lane_result [0:`SIMD_LANES-1];
    genvar k;
    generate
        for (k = 0; k < `SIMD_LANES; k = k + 1) begin : fma_lane
            bf16_fma_unit u_fma (
                .clk    (clk),
                .rst    (rst),
                .a      (rs1_data[k*16+15 : k*16]),
                .b      (rs2_data[k*16+15 : k*16]),
                .c      (rs3_data[k*16+15 : k*16]),
                .result (fma_lane_result[k])
            );
        end
    endgenerate
    wire [`DATA_WIDTH-1:0] fma_result = {fma_lane_result[3], fma_lane_result[2],
                                          fma_lane_result[1], fma_lane_result[0]};

    //------------------------------------------------------------------------
    // Result MUX: FMA or SIMD ALU
    //------------------------------------------------------------------------
    assign result = is_fma ? fma_result : simd_result;

    //------------------------------------------------------------------------
    // Branch logic (scalar, 64-bit signed comparison)
    //------------------------------------------------------------------------
    wire signed_lt = ($signed(rs1_data) < $signed(rs2_data));

    assign branch_taken = (branch_type == `BR_BLT &&  signed_lt) ||
                          (branch_type == `BR_BGE && !signed_lt);

    assign branch_target = pc_in + imm_ext[`PC_WIDTH-1:0];

    //------------------------------------------------------------------------
    // Data memory interface
    // Address comes from ALU result (rbase + offset for LD/ST)
    // Write data comes from rs2_data (decode remaps rs2 to rd field for ST)
    //------------------------------------------------------------------------
    assign dmem_addr    = simd_result[`DMEM_ADDR_W-1:0];
    assign dmem_wr_data = rs2_data;
    assign dmem_wr_en   = mem_write;

endmodule
