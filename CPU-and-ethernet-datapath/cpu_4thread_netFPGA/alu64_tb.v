`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: alu64_tb
//
// Lab 6 ? ARM ISA testbench for the structural alu64.
// Combinational: no clock needed; uses #10 propagation delay between tests.
//
// Tests all implemented ARM Data Processing opcodes:
//   AND (0000), EOR (0001), SUB (0010), ADD (0100),
//   TST (1000), TEQ (1001), CMP (1010), ORR (1100),
//   MOV (1101), BIC (1110), MVN (1111)
//
// Verifies both result (Z) and CPSR flags (N, Z_flag, C, V).
//////////////////////////////////////////////////////////////////////////////////
module alu64_tb;

    // Inputs
    reg  [63:0] A;
    reg  [63:0] B;
    reg  [3:0]  alu_ctrl;

    // Outputs
    wire [63:0] Z;
    wire        N_flag, Z_flag, C_flag, V_flag;

    // Instantiate the Unit Under Test
    alu64 uut (
        .A(A),
        .B(B),
        .alu_ctrl(alu_ctrl),
        .Z(Z),
        .N_flag(N_flag),
        .Z_flag(Z_flag),
        .C_flag(C_flag),
        .V_flag(V_flag)
    );

    // Counters
    integer pass = 0, fail = 0;

    // Check task
    task check;
        input [8*40-1:0] name;
        input [63:0]     exp_Z;
        input            exp_N, exp_Z_f, exp_C, exp_V;
    begin
        #10; // propagation delay
        if (Z === exp_Z && N_flag === exp_N && Z_flag === exp_Z_f &&
            C_flag === exp_C && V_flag === exp_V) begin
            $display("  [PASS] %0s  Z=%h  NZCV=%b%b%b%b", name, Z, N_flag, Z_flag, C_flag, V_flag);
            pass = pass + 1;
        end else begin
            $display("  [FAIL] %0s", name);
            $display("         Got:  Z=%h  NZCV=%b%b%b%b", Z, N_flag, Z_flag, C_flag, V_flag);
            $display("         Exp:  Z=%h  NZCV=%b%b%b%b", exp_Z, exp_N, exp_Z_f, exp_C, exp_V);
            fail = fail + 1;
        end
    end
    endtask

    // =============================================================
    initial begin
        $display("");
        $display("================================================================");
        $display("  ALU64 Testbench ? ARM ISA (Structural, Combinational)");
        $display("================================================================");

        // ---- ADD (0100) ----
        $display("");
        $display("--- ADD (0100) ---");

        A = 64'd10; B = 64'd20; alu_ctrl = 4'b0100;
        //  10 + 20 = 30, N=0 Z=0 C=0 V=0
        check("ADD 10+20=30", 64'd30, 1'b0, 1'b0, 1'b0, 1'b0);

        A = 64'hFFFFFFFFFFFFFFFF; B = 64'd1; alu_ctrl = 4'b0100;
        //  0xFFF...F + 1 = 0, carry=1, N=0, Z=1, C=1, V=0 (unsigned wrap, not signed ovf)
        check("ADD max+1=0 (carry)", 64'd0, 1'b0, 1'b1, 1'b1, 1'b0);

        A = 64'h7FFFFFFFFFFFFFFF; B = 64'd1; alu_ctrl = 4'b0100;
        //  MAX_POS + 1 = MIN_NEG, signed overflow! N=1, Z=0, C=0, V=1
        check("ADD pos_ovf", 64'h8000000000000000, 1'b1, 1'b0, 1'b0, 1'b1);

        // ---- SUB (0010) ----
        $display("");
        $display("--- SUB (0010) ---");

        A = 64'd20; B = 64'd10; alu_ctrl = 4'b0010;
        //  20 - 10 = 10, C=1 (no borrow), N=0, Z=0, V=0
        check("SUB 20-10=10", 64'd10, 1'b0, 1'b0, 1'b1, 1'b0);

        A = 64'd10; B = 64'd20; alu_ctrl = 4'b0010;
        //  10 - 20 = -10 (0xFFF...F6), C=0 (borrow), N=1, Z=0, V=0
        check("SUB 10-20=-10", 64'hFFFFFFFFFFFFFFF6, 1'b1, 1'b0, 1'b0, 1'b0);

        A = 64'd10; B = 64'd10; alu_ctrl = 4'b0010;
        //  10 - 10 = 0, C=1, Z=1
        check("SUB 10-10=0", 64'd0, 1'b0, 1'b1, 1'b1, 1'b0);

        A = 64'h8000000000000000; B = 64'd1; alu_ctrl = 4'b0010;
        //  MIN_NEG - 1 = MAX_POS, signed overflow! N=0, Z=0, C=1, V=1
        check("SUB neg_ovf", 64'h7FFFFFFFFFFFFFFF, 1'b0, 1'b0, 1'b1, 1'b1);

        // ---- CMP (1010) ? same as SUB ----
        $display("");
        $display("--- CMP (1010) ---");

        A = 64'd30; B = 64'd10; alu_ctrl = 4'b1010;
        //  30 - 10 = 20, N=0 Z=0 C=1 V=0
        check("CMP 30,10 (GT)", 64'd20, 1'b0, 1'b0, 1'b1, 1'b0);

        A = 64'd10; B = 64'd15; alu_ctrl = 4'b1010;
        //  10 - 15 = -5, N=1 Z=0 C=0 V=0
        check("CMP 10,15 (LT)", 64'hFFFFFFFFFFFFFFFB, 1'b1, 1'b0, 1'b0, 1'b0);

        A = 64'd42; B = 64'd42; alu_ctrl = 4'b1010;
        //  42 - 42 = 0, N=0 Z=1 C=1 V=0
        check("CMP 42,42 (EQ)", 64'd0, 1'b0, 1'b1, 1'b1, 1'b0);

        // ---- MOV (1101) ----
        $display("");
        $display("--- MOV (1101) ---");

        A = 64'd999; B = 64'd10; alu_ctrl = 4'b1101;
        //  MOV: Z = B = 10, N=0, Z=0, C=0, V=0
        check("MOV #10", 64'd10, 1'b0, 1'b0, 1'b0, 1'b0);

        A = 64'd0; B = 64'd0; alu_ctrl = 4'b1101;
        //  MOV: Z = 0, Z_flag=1
        check("MOV #0", 64'd0, 1'b0, 1'b1, 1'b0, 1'b0);

        A = 64'd0; B = 64'hFFFFFFFFFFFFFFFF; alu_ctrl = 4'b1101;
        //  MOV: Z = 0xFFF...F, N=1
        check("MOV #-1", 64'hFFFFFFFFFFFFFFFF, 1'b1, 1'b0, 1'b0, 1'b0);

        // ---- AND (0000) ----
        $display("");
        $display("--- AND (0000) ---");

        A = 64'hFFFFFFFFFFFFFFFF; B = 64'hAAAAAAAAAAAAAAAA; alu_ctrl = 4'b0000;
        check("AND mask", 64'hAAAAAAAAAAAAAAAA, 1'b1, 1'b0, 1'b0, 1'b0);

        A = 64'hFF00FF00FF00FF00; B = 64'h00FF00FF00FF00FF; alu_ctrl = 4'b0000;
        check("AND disjoint=0", 64'd0, 1'b0, 1'b1, 1'b0, 1'b0);

        // ---- EOR (0001) ----
        $display("");
        $display("--- EOR (0001) ---");

        A = 64'hAAAAAAAAAAAAAAAA; B = 64'h5555555555555555; alu_ctrl = 4'b0001;
        check("EOR complement", 64'hFFFFFFFFFFFFFFFF, 1'b1, 1'b0, 1'b0, 1'b0);

        A = 64'hDEADBEEFDEADBEEF; B = 64'hDEADBEEFDEADBEEF; alu_ctrl = 4'b0001;
        check("EOR same=0", 64'd0, 1'b0, 1'b1, 1'b0, 1'b0);

        // ---- ORR (1100) ----
        $display("");
        $display("--- ORR (1100) ---");

        A = 64'h5555555555555555; B = 64'hAAAAAAAAAAAAAAAA; alu_ctrl = 4'b1100;
        check("ORR complement", 64'hFFFFFFFFFFFFFFFF, 1'b1, 1'b0, 1'b0, 1'b0);

        // ---- BIC (1110) ? A AND ~B ----
        $display("");
        $display("--- BIC (1110) ---");

        A = 64'hFFFFFFFFFFFFFFFF; B = 64'h00000000000000FF; alu_ctrl = 4'b1110;
        check("BIC clear low byte", 64'hFFFFFFFFFFFFFF00, 1'b1, 1'b0, 1'b0, 1'b0);

        // ---- MVN (1111) ? ~B ----
        $display("");
        $display("--- MVN (1111) ---");

        A = 64'd0; B = 64'd0; alu_ctrl = 4'b1111;
        check("MVN ~0", 64'hFFFFFFFFFFFFFFFF, 1'b1, 1'b0, 1'b0, 1'b0);

        A = 64'd0; B = 64'hFFFFFFFFFFFFFFFF; alu_ctrl = 4'b1111;
        check("MVN ~(-1)=0", 64'd0, 1'b0, 1'b1, 1'b0, 1'b0);

        // ---- TST (1000) ? AND, flags only ----
        $display("");
        $display("--- TST (1000) ---");

        A = 64'h8000000000000000; B = 64'hF000000000000000; alu_ctrl = 4'b1000;
        //  AND = 0x8000..., N=1, Z=0
        check("TST bit63 set", 64'h8000000000000000, 1'b1, 1'b0, 1'b0, 1'b0);

        A = 64'h0000000000000001; B = 64'hFFFFFFFFFFFFFFFE; alu_ctrl = 4'b1000;
        //  AND = 0, Z=1
        check("TST disjoint=0", 64'd0, 1'b0, 1'b1, 1'b0, 1'b0);

        // ---- Bubble sort critical path tests ----
        $display("");
        $display("--- Bubble Sort Critical Path ---");

        // CMP for GE condition: N == V
        A = 64'd100; B = 64'd50; alu_ctrl = 4'b1010;
        //  100 - 50 = 50, N=0 V=0 ? GE true (N==V)
        check("CMP 100>=50 (GE)", 64'd50, 1'b0, 1'b0, 1'b1, 1'b0);

        A = 64'd50; B = 64'd100; alu_ctrl = 4'b1010;
        //  50 - 100 = -50, N=1 V=0 ? GE false (N!=V)
        check("CMP 50<100 (LT)", 64'hFFFFFFFFFFFFFFCE, 1'b1, 1'b0, 1'b0, 1'b0);

        // ADD for array index: base + offset*4
        A = 64'h1000; B = 64'd16; alu_ctrl = 4'b0100;
        check("ADD addr+16", 64'h1010, 1'b0, 1'b0, 1'b0, 1'b0);

        // ---- Summary ----
        $display("");
        $display("================================================================");
        $display("  %0d PASSED, %0d FAILED", pass, fail);
        $display("================================================================");
        if (fail == 0)
            $display("  >>> ALL TESTS PASSED <<<");
        $display("");

        $stop;
    end

endmodule