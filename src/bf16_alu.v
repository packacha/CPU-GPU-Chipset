//============================================================================
// bf16_alu.v — Single-lane BFloat16 ALU
// Supports: ADD, SUB, MUL, MAX, MOV, RELU
// Purely combinational — mirrors int16_alu.v interface
// Denormals flushed to zero. Truncation (no rounding).
// Target: Verilog-2001 only (ISE 10.1)
//============================================================================
`timescale 1ns / 1ps
`include "gpu_params.vh"

module bf16_alu (
    input  [3:0]          alu_op,
    input  [15:0]         a,
    input  [15:0]         b,
    output reg [15:0]     result
);

    //------------------------------------------------------------------------
    // Field extraction
    //------------------------------------------------------------------------
    wire        a_sign = a[15];
    wire [7:0]  a_exp  = a[14:7];
    wire [6:0]  a_mant = a[6:0];
    wire        b_sign = b[15];
    wire [7:0]  b_exp  = b[14:7];
    wire [6:0]  b_mant = b[6:0];

    // Special value detection
    wire a_is_zero   = (a_exp == 8'd0) && (a_mant == 7'd0);
    wire b_is_zero   = (b_exp == 8'd0) && (b_mant == 7'd0);
    wire a_is_inf    = (a_exp == 8'hFF) && (a_mant == 7'd0);
    wire b_is_inf    = (b_exp == 8'hFF) && (b_mant == 7'd0);
    wire a_is_nan    = (a_exp == 8'hFF) && (a_mant != 7'd0);
    wire b_is_nan    = (b_exp == 8'hFF) && (b_mant != 7'd0);
    wire a_is_denorm = (a_exp == 8'd0) && (a_mant != 7'd0);
    wire b_is_denorm = (b_exp == 8'd0) && (b_mant != 7'd0);

    //========================================================================
    // MUL block
    //========================================================================
    wire        mul_sign = a_sign ^ b_sign;

    // Exponent sum: 10-bit signed to detect overflow/underflow
    wire signed [9:0] mul_exp_raw = {2'b0, a_exp} + {2'b0, b_exp} - 10'sd127;

    // Mantissa product: {1, mant} * {1, mant} = 8x8 = 16 bits
    wire [7:0]  a_full = {1'b1, a_mant};
    wire [7:0]  b_full = {1'b1, b_mant};
    wire [15:0] mul_product = a_full * b_full;

    // Normalize: product[15] means result in [2,4), shift right 1
    wire        mul_norm_shift = mul_product[15];
    wire [6:0]  mul_norm_mant = mul_norm_shift ? mul_product[14:8]
                                               : mul_product[13:7];
    wire signed [9:0] mul_norm_exp = mul_norm_shift ? (mul_exp_raw + 10'sd1)
                                                    : mul_exp_raw;

    // Pack with special case priority
    wire [15:0] mul_result =
        (a_is_nan || b_is_nan)                                      ? `BF16_NAN :
        ((a_is_inf && (b_is_zero || b_is_denorm)) ||
         (b_is_inf && (a_is_zero || a_is_denorm)))                  ? `BF16_NAN :
        (a_is_inf || b_is_inf)                                      ? {mul_sign, 8'hFF, 7'd0} :
        (a_is_zero || b_is_zero || a_is_denorm || b_is_denorm)      ? {mul_sign, 15'd0} :
        (mul_norm_exp <= 10'sd0)                                    ? {mul_sign, 15'd0} :
        (mul_norm_exp >= 10'sd255)                                  ? {mul_sign, 8'hFF, 7'd0} :
        {mul_sign, mul_norm_exp[7:0], mul_norm_mant};

    //========================================================================
    // ADD/SUB block
    //========================================================================

    // For SUB, negate b's sign before addition
    wire add_b_sign = (alu_op == `ALU_SUB) ? ~b_sign : b_sign;

    // Sort operands by magnitude (compare original exp/mant, not sign)
    wire a_gt_b_mag = (a_exp > b_exp) ||
                      ((a_exp == b_exp) && (a_mant >= b_mant));

    wire [7:0]  large_exp  = a_gt_b_mag ? a_exp      : b_exp;
    wire [6:0]  large_mant = a_gt_b_mag ? a_mant     : b_mant;
    wire        large_sign = a_gt_b_mag ? a_sign      : add_b_sign;
    wire [7:0]  small_exp  = a_gt_b_mag ? b_exp       : a_exp;
    wire [6:0]  small_mant = a_gt_b_mag ? b_mant      : a_mant;
    wire        small_sign = a_gt_b_mag ? add_b_sign   : a_sign;

    wire large_is_zero = (large_exp == 8'd0);
    wire small_is_zero = (small_exp == 8'd0);

    // Extended mantissa: 9 bits = {1, mant[6:0], guard_bit}
    wire [8:0] large_full = large_is_zero ? 9'd0 : {1'b1, large_mant, 1'b0};
    wire [8:0] small_full_pre = small_is_zero ? 9'd0 : {1'b1, small_mant, 1'b0};

    // Alignment shift
    wire [7:0] exp_diff = large_exp - small_exp;
    wire [3:0] shift_amt = (exp_diff > 8'd9) ? 4'd9 : exp_diff[3:0];
    wire [8:0] small_full = small_full_pre >> shift_amt;

    // Effective operation
    wire eff_sub = (large_sign != small_sign);

    wire [9:0] add_raw = eff_sub ? ({1'b0, large_full} - {1'b0, small_full})
                                 : ({1'b0, large_full} + {1'b0, small_full});

    // Result sign = sign of the larger magnitude operand
    wire add_res_sign = large_sign;

    // Leading zero count for subtraction normalization (on add_raw[8:0])
    reg [3:0] lzc;
    always @(*) begin
        casez (add_raw[8:0])
            9'b1????????: lzc = 4'd0;
            9'b01???????: lzc = 4'd1;
            9'b001??????: lzc = 4'd2;
            9'b0001?????: lzc = 4'd3;
            9'b00001????: lzc = 4'd4;
            9'b000001???: lzc = 4'd5;
            9'b0000001??: lzc = 4'd6;
            9'b00000001?: lzc = 4'd7;
            9'b000000001: lzc = 4'd8;
            default:      lzc = 4'd9;
        endcase
    end

    // Normalization
    wire add_overflow = add_raw[9] && !eff_sub;

    // Shift result for normalization
    wire [8:0] add_shifted = add_overflow ? add_raw[9:1]
                                          : (add_raw[8:0] << lzc);

    // Exponent adjustment
    wire signed [9:0] add_exp_adj = add_overflow
        ? ({2'b0, large_exp} + 10'sd1)
        : ({2'b0, large_exp} - {6'd0, lzc});

    // Extract mantissa: after normalization, bit[8] is implicit 1
    // Mantissa = bits [7:1] (skip implicit 1 at [8], skip guard at [0])
    wire [6:0] add_final_mant = add_shifted[7:1];
    wire [7:0] add_final_exp  = add_exp_adj[7:0];

    // Effective b for inf checks
    wire add_b_is_inf = b_is_inf;
    wire add_b_is_nan = b_is_nan;
    wire add_b_is_zero = (b_is_zero || b_is_denorm);
    wire a_eff_zero = (a_is_zero || a_is_denorm);

    // Pack with special cases
    wire [15:0] add_result =
        (a_is_nan || b_is_nan)                                  ? `BF16_NAN :
        (a_is_inf && b_is_inf && (a_sign != add_b_sign))       ? `BF16_NAN :
        (a_is_inf)                                               ? a :
        (b_is_inf)                                               ? {add_b_sign, b[14:0]} :
        (a_eff_zero && add_b_is_zero)                            ? `BF16_ZERO_POS :
        (a_eff_zero)                                             ? {add_b_sign, b[14:0]} :
        (add_b_is_zero)                                          ? a :
        (add_raw == 10'd0)                                       ? `BF16_ZERO_POS :
        (add_exp_adj <= 10'sd0)                                  ? `BF16_ZERO_POS :
        (add_exp_adj >= 10'sd255)                                ? {add_res_sign, 8'hFF, 7'd0} :
        {add_res_sign, add_final_exp, add_final_mant};

    //========================================================================
    // MAX block
    //========================================================================
    wire a_gt_b_val =
        (a_is_nan)                      ? 1'b0 :
        (b_is_nan)                      ? 1'b1 :
        (a_sign != b_sign)              ? b_sign :
        (a_sign == 1'b0)                ? a_gt_b_mag :
                                          !a_gt_b_mag;

    wire [15:0] max_result = (a_is_nan || b_is_nan) ? `BF16_NAN :
                             a_gt_b_val ? a : b;

    //========================================================================
    // MOV / RELU
    //========================================================================
    wire [15:0] mov_result  = a;
    wire [15:0] relu_result = a[15] ? `BF16_ZERO_POS : a;

    //========================================================================
    // Output MUX
    //========================================================================
    always @(*) begin
        case (alu_op)
            `ALU_ADD:  result = add_result;
            `ALU_SUB:  result = add_result;
            `ALU_MUL:  result = mul_result;
            `ALU_MAX:  result = max_result;
            `ALU_MOV:  result = mov_result;
            `ALU_RELU: result = relu_result;
            default:   result = `BF16_ZERO_POS;
        endcase
    end

endmodule
