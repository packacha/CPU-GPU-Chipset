`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: EX_stage (Execute ? Combinational Only)
//
// Lab 6 ? ARM ISA. Barrel shifter + structural ALU + CPSR flag generation.
// No pipeline register ? that's in exmem_reg.v.
//
// Architecture:
//   R2 ? [Barrel Shifter] ? shifted_R2 ??
//                                        MUX ? operand2 ? [alu64] ? result + flags
//   sign_extended ?????????????????????????        ?
//                                              A = R1
//
// The ALU is structural: alu64 ? addsub64 ? adder8_comb ? full_adder (schematic)
//                              ? logic64 (gate-level)
//////////////////////////////////////////////////////////////////////////////////
module EX_stage(
    // Operands from ID/EX register
    input  [63:0] R1,              // Rn value (or base address)
    input  [63:0] R2,              // Rm value (or store data for STR)
    input  [63:0] sign_extended,   // Immediate / offset

    // Control from ID/EX register
    input         alu_src,         // 0=shifted register, 1=immediate
    input  [3:0]  ALU_op,          // ARM opcode [24:21]
    input  [4:0]  shift_amt,       // Barrel shifter amount
    input  [1:0]  shift_type,      // 00=LSL, 01=LSR, 10=ASR, 11=ROR

    // Outputs (all combinational ? latched by exmem_reg)
    output [63:0] alu_result,
    output [63:0] write_data,      // R2 pass-through for STR
    output        flag_N,          // Negative
    output        flag_Z,          // Zero
    output        flag_C,          // Carry
    output        flag_V           // Overflow
);

    // ================================================================
    // 1. Barrel Shifter on R2 (Rm)
    //    Behavioral ? supports all 4 ARM shift types (LSL/LSR/ASR/ROR)
    // ================================================================
    reg [63:0] shifted_R2;

    always @(*) begin
        case (shift_type)
            2'b00:   shifted_R2 = R2 << shift_amt;                                // LSL
            2'b01:   shifted_R2 = R2 >> shift_amt;                                // LSR
            2'b10:   shifted_R2 = $signed(R2) >>> shift_amt;                      // ASR
            2'b11:   shifted_R2 = (R2 >> shift_amt) | (R2 << (64 - shift_amt));  // ROR
            default: shifted_R2 = R2;
        endcase
    end

    // ================================================================
    // 2. Operand2 MUX
    // ================================================================
    wire [63:0] operand2 = alu_src ? sign_extended : shifted_R2;

    // ================================================================
    // 3. Structural ALU (alu64)
    // ================================================================
    alu64 u_alu (
        .A(R1),
        .B(operand2),
        .alu_ctrl(ALU_op),
        .Z(alu_result),
        .N_flag(flag_N),
        .Z_flag(flag_Z),
        .C_flag(flag_C),
        .V_flag(flag_V)
    );

    // ================================================================
    // 4. Store data pass-through (for STR)
    // ================================================================
    assign write_data = R2;

endmodule