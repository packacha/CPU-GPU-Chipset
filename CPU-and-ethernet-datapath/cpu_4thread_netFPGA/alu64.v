`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: alu64
//
// Lab 6 ? ARM ISA ALU. Fully combinational. No clk, no reset.
//
// Uses structural sub-modules:
//   addsub64  ?  adder8_comb  ?  full_adder (schematic-generated)
//   logic64   (gate-level AND/OR/XNOR)
//
// ARM Data Processing opcodes (alu_ctrl = inst[24:21]):
//   0000 AND    0100 ADD    1000 TST    1100 ORR
//   0001 EOR    0101 ADC*   1001 TEQ    1101 MOV
//   0010 SUB    0110 SBC*   1010 CMP    1110 BIC
//   0011 RSB*   0111 RSC*   1011 CMN*   1111 MVN
//
//   * = not yet implemented (defaults to ADD for safety / LDR/STR addr calc)
//
// Outputs: Z (result), N_flag, Z_flag, C_flag, V_flag
//////////////////////////////////////////////////////////////////////////////////
module alu64 (
    input  [63:0] A,          // Rn (first operand)
    input  [63:0] B,          // Operand2 (already shifted or immediate)
    input  [3:0]  alu_ctrl,   // ARM opcode [24:21]
    output [63:0] Z,          // ALU result
    output        N_flag,     // Negative  (Z[63])
    output        Z_flag,     // Zero      (Z == 0)
    output        C_flag,     // Carry out
    output        V_flag      // Signed overflow
);

    // ================================================================
    // 1. Arithmetic Unit ? structural addsub64
    // ================================================================
    // sub_mode: 1 for SUB(0010), CMP(1010); 0 for ADD(0100), CMN(1011)
    wire is_sub = (alu_ctrl == 4'b0010) ||   // SUB
                  (alu_ctrl == 4'b1010);      // CMP

    wire [63:0] arith_result;
    wire        arith_cout;    // carry-out from MSB (= C flag for arithmetic)

    addsub64 u_addsub (
        .A(A),
        .B(B),
        .sub_mode(is_sub),
        .S(arith_result),
        .carry_out(arith_cout)   // This is carry-out, not signed overflow
    );

    // Signed overflow (V flag) for arithmetic operations:
    //   B_eff[63] = B[63] ^ sub_mode  (effective MSB after XOR inversion)
    //   V = (A[63] == B_eff[63]) && (result[63] != A[63])
    wire b_eff_msb   = B[63] ^ is_sub;
    wire arith_V     = (~(A[63] ^ b_eff_msb)) & (arith_result[63] ^ A[63]);

    // ================================================================
    // 2. Logic Unit ? structural logic64 + behavioral extras
    // ================================================================
    wire [63:0] and_out, or_out, xnor_out;

    logic64 u_logic (
        .A(A),
        .B(B),
        .AND_out(and_out),
        .OR_out(or_out),
        .XNOR_out(xnor_out)
    );

    // Additional logic ops (behavioral ? trivial gate-level)
    wire [63:0] eor_out = A ^ B;       // EOR (0001)
    wire [63:0] bic_out = A & (~B);    // BIC (1110): bit clear
    wire [63:0] mvn_out = ~B;          // MVN (1111): bitwise NOT

    // ================================================================
    // 3. Output MUX ? select result based on alu_ctrl
    // ================================================================
    reg [63:0] mux_Z;
    reg        mux_C;

    always @(*) begin
        mux_Z = arith_result;       // safe default (ADD)
        mux_C = arith_cout;         // safe default

        case (alu_ctrl)
            // --- Arithmetic (use structural addsub64) ---
            4'b0100: begin                       // ADD
                mux_Z = arith_result;
                mux_C = arith_cout;
            end
            4'b0010: begin                       // SUB
                mux_Z = arith_result;
                mux_C = arith_cout;
            end
            4'b1010: begin                       // CMP (same as SUB)
                mux_Z = arith_result;
                mux_C = arith_cout;
            end

            // --- Logic (use structural logic64 + extras) ---
            4'b0000: begin                       // AND
                mux_Z = and_out;
                mux_C = 1'b0;
            end
            4'b0001: begin                       // EOR
                mux_Z = eor_out;
                mux_C = 1'b0;
            end
            4'b1000: begin                       // TST (AND, flags only)
                mux_Z = and_out;
                mux_C = 1'b0;
            end
            4'b1001: begin                       // TEQ (EOR, flags only)
                mux_Z = eor_out;
                mux_C = 1'b0;
            end
            4'b1011: begin 			 // CMN
		mux_Z = arith_result;
		mux_C = arith_cout;
	    end
            4'b1100: begin                       // ORR
                mux_Z = or_out;
                mux_C = 1'b0;
            end
            4'b1110: begin                       // BIC (A & ~B)
                mux_Z = bic_out;
                mux_C = 1'b0;
            end
            4'b1111: begin                       // MVN (~B)
                mux_Z = mvn_out;
                mux_C = 1'b0;
            end

            // --- Move ---
            4'b1101: begin                       // MOV (pass-through B)
                mux_Z = B;
                mux_C = 1'b0;
            end

            // --- Not yet implemented: ADC, SBC, RSB, RSC, CMN ---
            // Default to ADD (safe for LDR/STR address calculation)
            default: begin
                mux_Z = arith_result;
                mux_C = arith_cout;
            end
        endcase
    end

    // ================================================================
    // 4. Output assignments
    // ================================================================
    assign Z = mux_Z;

    // CPSR flags
    assign N_flag = mux_Z[63];
    assign Z_flag = (mux_Z == 64'd0);
    assign C_flag = mux_C;

    // V flag: only meaningful for arithmetic ops, 0 for logic/MOV
    wire is_arith = (alu_ctrl == 4'b0100) ||   // ADD
                    (alu_ctrl == 4'b0010) ||   // SUB
                    (alu_ctrl == 4'b1010) ||   // CMP
                    (alu_ctrl == 4'b1011);     // CMN
    assign V_flag = is_arith ? arith_V : 1'b0;

endmodule
