//============================================================================
// bf16_fma_unit.v — Single-lane BFloat16 Fused Multiply-Add (2-stage pipeline)
// Computes: result = A × B + C with single rounding (fused)
// Internal precision: 18-bit mantissa (16-bit product + 2 guard bits)
// Stage 1: Multiply + Alignment (registered at posedge clk)
// Stage 2: Add/Sub + Normalize + Output MUX (combinational from stage 1 regs)
// Denormals flushed to zero. Truncation (no rounding).
// Target: Verilog-2001 only (ISE 10.1)
//============================================================================
`timescale 1ns / 1ps
`include "gpu_params.vh"

module bf16_fma_unit (
    input         clk,
    input         rst,
    input  [15:0] a,           // multiplicand
    input  [15:0] b,           // multiplier
    input  [15:0] c,           // addend
    output reg [15:0] result
);

    //========================================================================
    // STAGE 1 — Multiply + Alignment (combinational)
    //========================================================================

    //------------------------------------------------------------------------
    // Field extraction
    //------------------------------------------------------------------------
    wire        a_sign = a[15];
    wire [7:0]  a_exp  = a[14:7];
    wire [6:0]  a_mant = a[6:0];
    wire        b_sign = b[15];
    wire [7:0]  b_exp  = b[14:7];
    wire [6:0]  b_mant = b[6:0];
    wire        c_sign = c[15];
    wire [7:0]  c_exp  = c[14:7];
    wire [6:0]  c_mant = c[6:0];

    // Special value detection
    wire a_is_zero   = (a_exp == 8'd0) && (a_mant == 7'd0);
    wire b_is_zero   = (b_exp == 8'd0) && (b_mant == 7'd0);
    wire c_is_zero   = (c_exp == 8'd0) && (c_mant == 7'd0);
    wire a_is_inf    = (a_exp == 8'hFF) && (a_mant == 7'd0);
    wire b_is_inf    = (b_exp == 8'hFF) && (b_mant == 7'd0);
    wire c_is_inf    = (c_exp == 8'hFF) && (c_mant == 7'd0);
    wire a_is_nan    = (a_exp == 8'hFF) && (a_mant != 7'd0);
    wire b_is_nan    = (b_exp == 8'hFF) && (b_mant != 7'd0);
    wire c_is_nan    = (c_exp == 8'hFF) && (c_mant != 7'd0);
    wire a_is_denorm = (a_exp == 8'd0) && (a_mant != 7'd0);
    wire b_is_denorm = (b_exp == 8'd0) && (b_mant != 7'd0);
    wire c_is_denorm = (c_exp == 8'd0) && (c_mant != 7'd0);

    wire ab_is_zero = a_is_zero || b_is_zero || a_is_denorm || b_is_denorm;
    wire c_eff_zero = c_is_zero || c_is_denorm;

    //------------------------------------------------------------------------
    // Multiply: A × B
    //------------------------------------------------------------------------
    wire        mul_sign = a_sign ^ b_sign;
    wire signed [9:0] mul_exp_raw = {2'b0, a_exp} + {2'b0, b_exp} - 10'sd127;

    wire [7:0]  a_full = {1'b1, a_mant};
    wire [7:0]  b_full = {1'b1, b_mant};
    wire [15:0] product = a_full * b_full;  // 8×8 = 16 bits, infers mult18x18

    // Normalize product and widen to 18 bits
    wire mul_norm = product[15];
    wire signed [9:0] mul_exp_norm = mul_norm ? (mul_exp_raw + 10'sd1)
                                              : mul_exp_raw;
    wire [17:0] mul_mant_wide = mul_norm ? {1'b1, product[14:0], 2'b0}
                                         : {1'b1, product[13:0], 3'b0};

    //------------------------------------------------------------------------
    // C widening to 18 bits
    //------------------------------------------------------------------------
    wire [17:0] c_mant_wide = {1'b1, c_mant, 10'b0};

    //------------------------------------------------------------------------
    // Alignment: shift smaller operand to match larger exponent
    //------------------------------------------------------------------------
    wire signed [9:0] s_mul_exp = mul_exp_norm;
    wire signed [9:0] s_c_exp   = {2'b0, c_exp};

    wire mul_exp_ge = (s_mul_exp >= s_c_exp);
    wire signed [9:0] abs_diff = mul_exp_ge ? (s_mul_exp - s_c_exp)
                                            : (s_c_exp - s_mul_exp);
    wire [4:0] shift_amt = (abs_diff > 10'sd18) ? 5'd18 : abs_diff[4:0];

    // Magnitude comparison for subtraction sign
    wire mul_mag_ge = (s_mul_exp > s_c_exp) ||
                      ((s_mul_exp == s_c_exp) && (mul_mant_wide >= c_mant_wide));

    // Sort by magnitude and align
    wire [17:0] large_mant = mul_mag_ge ? mul_mant_wide : c_mant_wide;
    wire [17:0] small_pre  = mul_mag_ge ? c_mant_wide   : mul_mant_wide;
    wire [17:0] small_mant = small_pre >> shift_amt;
    wire signed [9:0] aligned_exp = mul_mag_ge ? s_mul_exp : s_c_exp;

    //------------------------------------------------------------------------
    // Effective operation and result sign (Stage 1 combinational)
    //------------------------------------------------------------------------
    wire eff_sub  = (mul_sign != c_sign);
    wire res_sign = eff_sub ? (mul_mag_ge ? mul_sign : c_sign) : mul_sign;

    //------------------------------------------------------------------------
    // Standalone multiply result (for c_eff_zero fast path)
    //------------------------------------------------------------------------
    wire [6:0] mul_only_mant = mul_mant_wide[16:10];
    wire [15:0] mul_only_result =
        (mul_exp_norm <= 10'sd0)   ? {mul_sign, 15'd0} :
        (mul_exp_norm >= 10'sd255) ? {mul_sign, 8'hFF, 7'd0} :
        {mul_sign, mul_exp_norm[7:0], mul_only_mant};

    //------------------------------------------------------------------------
    // Special case flags
    //------------------------------------------------------------------------
    wire any_nan = a_is_nan || b_is_nan || c_is_nan;
    wire mul_inf = a_is_inf || b_is_inf;
    wire inf_times_zero = (a_is_inf && (b_is_zero || b_is_denorm)) ||
                          (b_is_inf && (a_is_zero || a_is_denorm));

    //========================================================================
    // STAGE 1 → STAGE 2 PIPELINE REGISTER
    //========================================================================
    reg [17:0] s1_large_mant;
    reg [17:0] s1_small_mant;
    reg signed [9:0] s1_aligned_exp;
    reg        s1_eff_sub;
    reg        s1_res_sign;
    reg        s1_mul_sign;
    reg        s1_c_sign;
    reg        s1_ab_is_zero;
    reg        s1_c_eff_zero;
    reg        s1_any_nan;
    reg        s1_mul_inf;
    reg        s1_inf_times_zero;
    reg        s1_c_is_inf;
    reg [15:0] s1_c;
    reg [15:0] s1_mul_only_result;

    always @(posedge clk) begin
        if (rst) begin
            s1_large_mant      <= 18'd0;
            s1_small_mant      <= 18'd0;
            s1_aligned_exp     <= 10'sd0;
            s1_eff_sub         <= 1'b0;
            s1_res_sign        <= 1'b0;
            s1_mul_sign        <= 1'b0;
            s1_c_sign          <= 1'b0;
            s1_ab_is_zero      <= 1'b0;
            s1_c_eff_zero      <= 1'b0;
            s1_any_nan         <= 1'b0;
            s1_mul_inf         <= 1'b0;
            s1_inf_times_zero  <= 1'b0;
            s1_c_is_inf        <= 1'b0;
            s1_c               <= 16'd0;
            s1_mul_only_result <= 16'd0;
        end else begin
            s1_large_mant      <= large_mant;
            s1_small_mant      <= small_mant;
            s1_aligned_exp     <= aligned_exp;
            s1_eff_sub         <= eff_sub;
            s1_res_sign        <= res_sign;
            s1_mul_sign        <= mul_sign;
            s1_c_sign          <= c_sign;
            s1_ab_is_zero      <= ab_is_zero;
            s1_c_eff_zero      <= c_eff_zero;
            s1_any_nan         <= any_nan;
            s1_mul_inf         <= mul_inf;
            s1_inf_times_zero  <= inf_times_zero;
            s1_c_is_inf        <= c_is_inf;
            s1_c               <= c;
            s1_mul_only_result <= mul_only_result;
        end
    end

    //========================================================================
    // STAGE 2 — Add/Sub + Normalize + Output MUX (combinational from regs)
    //========================================================================

    //------------------------------------------------------------------------
    // Add / Subtract
    //------------------------------------------------------------------------
    wire [18:0] sum = s1_eff_sub ? ({1'b0, s1_large_mant} - {1'b0, s1_small_mant})
                                 : ({1'b0, s1_large_mant} + {1'b0, s1_small_mant});

    //------------------------------------------------------------------------
    // Normalization
    //------------------------------------------------------------------------
    wire add_overflow = sum[18] && !s1_eff_sub;

    // 18-bit leading zero count (for subtraction cancellation)
    reg [4:0] lzc;
    always @(*) begin
        casez (sum[17:0])
            18'b1?????????????????: lzc = 5'd0;
            18'b01????????????????: lzc = 5'd1;
            18'b001???????????????: lzc = 5'd2;
            18'b0001??????????????: lzc = 5'd3;
            18'b00001?????????????: lzc = 5'd4;
            18'b000001????????????: lzc = 5'd5;
            18'b0000001???????????: lzc = 5'd6;
            18'b00000001??????????: lzc = 5'd7;
            18'b000000001?????????: lzc = 5'd8;
            18'b0000000001????????: lzc = 5'd9;
            18'b00000000001???????: lzc = 5'd10;
            18'b000000000001??????: lzc = 5'd11;
            18'b0000000000001?????: lzc = 5'd12;
            18'b00000000000001????: lzc = 5'd13;
            18'b000000000000001???: lzc = 5'd14;
            18'b0000000000000001??: lzc = 5'd15;
            18'b00000000000000001?: lzc = 5'd16;
            18'b000000000000000001: lzc = 5'd17;
            default:                lzc = 5'd18;
        endcase
    end

    // Normalized mantissa and exponent
    wire [17:0] norm_mant = add_overflow ? sum[18:1]
                                         : (sum[17:0] << lzc);
    wire signed [9:0] exp_after_lzc = s1_aligned_exp - {{5{1'b0}}, lzc};
    wire signed [9:0] norm_exp = add_overflow ? (s1_aligned_exp + 10'sd1)
                                              : exp_after_lzc;

    // Pack to BF16: implicit 1 at bit 17, mantissa = bits [16:10]
    wire [6:0] final_mant = norm_mant[16:10];
    wire [7:0] final_exp  = norm_exp[7:0];

    //------------------------------------------------------------------------
    // Normal FMA result
    //------------------------------------------------------------------------
    wire [15:0] fma_normal =
        (sum == 19'd0)           ? `BF16_ZERO_POS :
        (norm_exp <= 10'sd0)     ? `BF16_ZERO_POS :
        (norm_exp >= 10'sd255)   ? {s1_res_sign, 8'hFF, 7'd0} :
        {s1_res_sign, final_exp, final_mant};

    //------------------------------------------------------------------------
    // Special case priority + output MUX (from registered flags)
    //------------------------------------------------------------------------
    always @(*) begin
        if (s1_any_nan || s1_inf_times_zero)
            result = `BF16_NAN;
        else if (s1_mul_inf && s1_c_is_inf && (s1_mul_sign != s1_c_sign))
            result = `BF16_NAN;          // inf + (-inf)
        else if (s1_mul_inf)
            result = {s1_mul_sign, 8'hFF, 7'd0};
        else if (s1_c_is_inf)
            result = s1_c;
        else if (s1_ab_is_zero && s1_c_eff_zero)
            result = `BF16_ZERO_POS;
        else if (s1_ab_is_zero)
            result = s1_c;              // 0×B + C = C
        else if (s1_c_eff_zero)
            result = s1_mul_only_result; // A×B + 0
        else
            result = fma_normal;
    end

endmodule
