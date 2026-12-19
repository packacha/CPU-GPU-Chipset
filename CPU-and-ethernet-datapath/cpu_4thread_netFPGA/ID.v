`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: ID (Instruction Decode / Register File) ? Quad-Thread
//
// Changes from single-thread:
//   - Register file expanded from 16 to 64 entries (4 threads × 16 regs)
//     Address = {thread_id[1:0], reg_number[3:0]}
//   - Writeback uses wb_thread_id to target the correct thread's registers
//   - CPSR flags are now per-thread (4 sets of N,Z,C,V stored in processor.v)
//     This module receives the correct thread's flags via cpsr_N/Z/C/V inputs
//   - thread_id is passed in from ifid_reg and forwarded as branch_thread_id
//
// ARM Instruction fields decoded (unchanged):
//   [31:28] cond       ? condition code
//   [27:26] op_class   ? 00=DP, 01=LDR/STR
//   [25]    I_bit      ? DP: 1=imm, 0=reg;  LDR/STR: 0=imm offset, 1=reg offset
//   [24:21] opcode     ? DP: ARM opcode ? alu_ctrl
//   [20]    S_bit/L_bit? DP: update flags; LDR/STR: 1=Load 0=Store
//   [19:16] Rn         ? source reg 1 / base address
//   [15:12] Rd         ? destination reg / store source
//   [11:0]  operand2   ? DP: imm8+rotate or shift+Rm; LDR/STR: offset12
//////////////////////////////////////////////////////////////////////////////////
module ID(
    input             clk,
    input             rst,
    input      [31:0] i_inst,

    // Write-back from WB stage (includes thread_id for correct partition)
    input      [3:0]  waddr,          // register number (4-bit)
    input      [63:0] wdata,
    input             i_WRegEn,
    input      [1:0]  wb_thread_id,   // which thread's register file to write

    // PC from IF/ID
    input      [10:0] ifid_pc,

    // Thread ID from IF/ID pipeline register
    input      [1:0]  thread_id,      // current thread in decode

    // Register read outputs
    output     [63:0] r0data,          // Rn value (or base address)
    output     [63:0] r1data,          // Rm value (DP) or Rd value (STR)
    output     [63:0] o_sign_extended, // immediate / offset

    // Control signals
    output     [3:0]  o_WReg1,         // Destination register (Rd)
    output reg        o_WRegEn,
    output reg        o_WMemEn,
    output reg        o_RMemEn,
    output reg        ctrl_branch,
    output reg        ctrl_mem2reg,
    output     [63:0] branch_addr,
    output reg        alusrc,
    output reg [3:0]  ALU_op,
    output reg        o_set_flags,

    // Barrel shifter control
    output     [4:0]  o_shift_amt,
    output     [1:0]  o_shift_type,

    // Per-thread CPSR flags (selected externally by thread_id)
    input             cpsr_N,
    input             cpsr_Z,
    input             cpsr_C,
    input             cpsr_V
);

    // ================================================================
    // Register File: 64 × 64-bit (4 threads × 16 ARM registers)
    //   Address = {thread_id[1:0], reg_number[3:0]}
    // ================================================================
    reg [63:0] register_file [0:63];
    integer i;
	

    always @(posedge clk) begin
            if (i_WRegEn)
                register_file[{wb_thread_id, waddr}] <= wdata;
    end

    // ================================================================
    // ARM Instruction Field Extraction
    // ================================================================
    wire [3:0]  cond       = i_inst[31:28];
    wire [1:0]  op_class   = i_inst[27:26];
    wire        I_bit      = i_inst[25];
    wire [3:0]  opcode     = i_inst[24:21];
    wire        U_bit      = i_inst[23];
    wire        S_bit      = i_inst[20];
    wire        L_bit      = i_inst[20];
    wire [3:0]  Rn         = i_inst[19:16];
    wire [3:0]  Rd         = i_inst[15:12];

    // Register operand fields (DP)
    wire [3:0]  Rm         = i_inst[3:0];
    wire [4:0]  shift_amt  = i_inst[11:7];
    wire [1:0]  shift_type = i_inst[6:5];

    // Immediate operand (DP): imm8 rotated right by rotate*2
    wire [3:0]  rotate     = i_inst[11:8];
    wire [7:0]  imm8       = i_inst[7:0];

    // Offset (LDR/STR): unsigned 12-bit immediate
    wire [11:0] offset12   = i_inst[11:0];

    // ================================================================
    // Immediate computation (DP)
    // ================================================================
    reg  [31:0] imm32;
    wire [4:0]  rot_amt    = {rotate, 1'b0};
    wire [31:0] imm32_raw  = {24'b0, imm8};

    always @(*) begin
        if (rotate == 4'd0)
            imm32 = imm32_raw;
        else
            imm32 = (imm32_raw >> rot_amt) | (imm32_raw << (6'd32 - {1'b0, rot_amt}));
    end

    // ================================================================
    // Instruction class detection
    // ================================================================
    wire is_nop        = (i_inst == 32'd0);
    
    wire is_load_store = (op_class == 2'b01);
    wire is_load       = is_load_store &  L_bit;
    wire is_store      = is_load_store & ~L_bit;
    wire is_test_op    = (opcode[3:2] == 2'b10);

    // Branch instructions
    wire is_branch     = (i_inst[27:25] == 3'b101) && !is_nop;
    wire is_bx         = !is_nop && (i_inst[27:20] == 8'b00010010)
                                 && (i_inst[7:4]   == 4'b0001);

    wire is_dp         = (op_class == 2'b00) && !is_nop && !is_bx;
    // ================================================================
    // Condition evaluator
    // ================================================================
    reg cond_pass;
    always @(*) begin
        case (cond)
            4'b0000: cond_pass = cpsr_Z;
            4'b0001: cond_pass = ~cpsr_Z;
            4'b0010: cond_pass = cpsr_C;
            4'b0011: cond_pass = ~cpsr_C;
            4'b0100: cond_pass = cpsr_N;
            4'b0101: cond_pass = ~cpsr_N;
            4'b0110: cond_pass = cpsr_V;
            4'b0111: cond_pass = ~cpsr_V;
            4'b1000: cond_pass = cpsr_C & ~cpsr_Z;
            4'b1001: cond_pass = ~cpsr_C | cpsr_Z;
            4'b1010: cond_pass = (cpsr_N == cpsr_V);
            4'b1011: cond_pass = (cpsr_N != cpsr_V);
            4'b1100: cond_pass = ~cpsr_Z & (cpsr_N == cpsr_V);
            4'b1101: cond_pass = cpsr_Z | (cpsr_N != cpsr_V);
            4'b1110: cond_pass = 1'b1;
            4'b1111: cond_pass = 1'b0;
        endcase
    end

    // ================================================================
    // Branch target computation
    // ================================================================
    wire [23:0] branch_imm24    = i_inst[23:0];
    wire [63:0] branch_offset64 = {{38{branch_imm24[23]}}, branch_imm24, 2'b00};
    wire [63:0] branch_target_b = {53'd0, ifid_pc} + 64'd4 + branch_offset64;

    // BX target: register[Rm] (use thread-qualified address)
    wire [3:0]  bx_rm            = i_inst[3:0];
    wire [63:0] branch_target_bx = register_file[{thread_id, bx_rm}];

    // ================================================================
    // Immediate / offset MUX
    // ================================================================
    wire [63:0] dp_imm     = {32'd0, imm32};
    wire [63:0] ls_offset  = {52'd0, offset12};
    wire [63:0] imm_extended = is_load_store ? ls_offset : dp_imm;

    // ================================================================
    // Register file read port addresses (thread-qualified)
    // ================================================================
    wire [3:0] r0addr = Rn;
    wire [3:0] r1addr = is_store ? Rd : Rm;

    // PC-relative addressing: when Rn=r15 (PC), substitute ARM PC value
    wire        rn_is_pc    = (Rn == 4'd15);
    wire [63:0] arm_pc_value = {53'd0, ifid_pc} + 64'd4;

    assign r0data = rn_is_pc ? arm_pc_value : register_file[{thread_id, r0addr}];
    assign r1data = register_file[{thread_id, r1addr}];

    // ================================================================
    // Output assignments
    // ================================================================
    assign o_WReg1         = Rd;
    assign o_sign_extended = imm_extended;
    assign o_shift_amt     = shift_amt;
    assign o_shift_type    = shift_type;
    assign branch_addr     = is_bx ? branch_target_bx : branch_target_b;

    // ================================================================
    // Control Unit (identical logic to single-thread)
    // ================================================================
    always @(*) begin
        o_WRegEn     = 1'b0;
        o_WMemEn     = 1'b0;
        o_RMemEn     = 1'b0;
        ctrl_mem2reg = 1'b0;
        ctrl_branch  = 1'b0;
        alusrc       = 1'b0;
        ALU_op       = 4'b0100;
        o_set_flags  = 1'b0;

        if (is_branch) begin
            ctrl_branch = cond_pass;
        end
        else if (is_bx) begin
            ctrl_branch = cond_pass;
        end
        else if (is_dp) begin
            ALU_op      = opcode;
            alusrc      = I_bit;
            o_WRegEn    = !is_test_op;
            o_set_flags = S_bit | is_test_op;
        end
        else if (is_load) begin
            alusrc       = 1'b1;
            ALU_op       = U_bit ? 4'b0100 : 4'b0010;
            o_RMemEn     = 1'b1;
            o_WRegEn     = 1'b1;
            ctrl_mem2reg = 1'b1;
        end
        else if (is_store) begin
            alusrc       = 1'b1;
            ALU_op       = U_bit ? 4'b0100 : 4'b0010;
            o_WMemEn     = 1'b1;
        end
    end

endmodule
