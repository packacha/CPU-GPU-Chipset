//============================================================================
// simd_alu.v — 4-lane SIMD ALU wrapper
// Slices 64-bit operands into 4x16-bit lanes, instantiates int16_alu
// and bf16_alu per lane. dtype selects between int16 and BF16 outputs.
// Target: Verilog-2001 only (ISE 10.1)
//============================================================================
`timescale 1ns / 1ps
`include "gpu_params.vh"

module simd_alu (
    input  [3:0]                alu_op,
    input  [2:0]                dtype,
    input  [`DATA_WIDTH-1:0]    operand_a,
    input  [`DATA_WIDTH-1:0]    operand_b,
    output [`DATA_WIDTH-1:0]    result
);

    // Per-lane results
    wire [15:0] lane_result [0:`SIMD_LANES-1];
    wire [15:0] bf16_lane_result [0:`SIMD_LANES-1];

    // genvar outside generate block (Verilog-2001)
    genvar i;
    genvar j;

    generate
        for (i = 0; i < `SIMD_LANES; i = i + 1) begin : lane
            int16_alu u_alu (
                .alu_op (alu_op),
                .a      (operand_a[i*16+15 : i*16]),
                .b      (operand_b[i*16+15 : i*16]),
                .result (lane_result[i])
            );
        end
    endgenerate

    generate
        for (j = 0; j < `SIMD_LANES; j = j + 1) begin : bf16_lane
            bf16_alu u_bf16 (
                .alu_op (alu_op),
                .a      (operand_a[j*16+15 : j*16]),
                .b      (operand_b[j*16+15 : j*16]),
                .result (bf16_lane_result[j])
            );
        end
    endgenerate

    // Concatenate lane results
    wire [`DATA_WIDTH-1:0] int_result = {lane_result[3], lane_result[2],
                                          lane_result[1], lane_result[0]};

    wire [`DATA_WIDTH-1:0] bf16_result = {bf16_lane_result[3], bf16_lane_result[2],
                                           bf16_lane_result[1], bf16_lane_result[0]};

    // dtype selects between int16 and BF16 paths
    assign result = (dtype == `DTYPE_BF16) ? bf16_result : int_result;

endmodule
