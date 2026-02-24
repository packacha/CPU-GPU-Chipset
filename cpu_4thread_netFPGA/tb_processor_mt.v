`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Testbench: tb_processor_mt  ?  INCREMENTAL VERIFICATION LEVEL 4
//
// Focus: Hand-written bubble sort on 5-element array
//
//   Thread 0: Bubble sort 5 elements in DMEM[200..204]
//             Input:  {50, 10, 40, 20, 30}
//             Output: {10, 20, 30, 40, 50}
//
//   Thread 1: Same sort on different data at DMEM[210..214]
//             Input:  {5, 3, 1, 4, 2}
//             Output: {1, 2, 3, 4, 5}
//
//   Thread 2: Already-sorted array at DMEM[220..224] (verify no corruption)
//             Input:  {1, 2, 3, 4, 5}
//             Output: {1, 2, 3, 4, 5}
//
//   Thread 3: Reverse-sorted (worst case) at DMEM[230..234]
//             Input:  {5, 4, 3, 2, 1}
//             Output: {1, 2, 3, 4, 5}
//
// Algorithm (hand-written ARM, no stack/frame pointer):
//   r6 = base address
//   r7 = N = 5
//   for (r0 = 0; r0 < N-1; r0++) {        // outer: i
//     for (r1 = r0+1; r1 < N; r1++) {      // inner: j
//       r2 = DMEM[r6 + r0]                 // array[i]
//       r3 = DMEM[r6 + r1]                 // array[j]
//       if (r2 > r3) {                     // swap needed
//         DMEM[r6 + r0] = r3
//         DMEM[r6 + r1] = r2
//       }
//     }
//   }
//
// Implementation uses r4 = base+i, r5 = base+j as pointers.
// This avoids complex addressing and uses only verified instructions.
//////////////////////////////////////////////////////////////////////////////////

module tb_processor_mt;

    reg clk, rst;
    reg intf_wen_imem;
    reg [8:0] intf_addr_imem;
    reg [31:0] intf_data_imem;
    wire [31:0] intf_dout_imem;

    reg web;
    reg [63:0] dinb;
    reg [7:0] addrb;
    wire [63:0] doutb;

    wire [3:0] dbg_cpsr_0, dbg_cpsr_1, dbg_cpsr_2, dbg_cpsr_3;
    wire [1:0] dbg_thread_id;

    processor uut(
        .clk(clk), .rst(rst),
        .intf_wen_imem(intf_wen_imem), .intf_addr_imem(intf_addr_imem),
        .intf_data_imem(intf_data_imem), .intf_dout_imem(intf_dout_imem),
        .web(web), .dinb(dinb), .addrb(addrb), .doutb(doutb),
        .dbg_cpsr_0(dbg_cpsr_0), .dbg_cpsr_1(dbg_cpsr_1),
        .dbg_cpsr_2(dbg_cpsr_2), .dbg_cpsr_3(dbg_cpsr_3),
        .dbg_thread_id(dbg_thread_id)
    );

    always #5 clk = ~clk;

    // ================================================================
    // ARM Encoding Helpers
    // ================================================================
    function [31:0] arm_dp_imm;
        input [3:0] cond, opcode; input [0:0] S; input [3:0] Rn, Rd, rotate; input [7:0] imm8;
        arm_dp_imm = {cond, 2'b00, 1'b1, opcode, S[0], Rn, Rd, rotate, imm8};
    endfunction
    function [31:0] arm_dp_reg;
        input [3:0] cond, opcode; input [0:0] S; input [3:0] Rn, Rd; input [4:0] sh; input [1:0] st; input [3:0] Rm;
        arm_dp_reg = {cond, 2'b00, 1'b0, opcode, S[0], Rn, Rd, sh, st, 1'b0, Rm};
    endfunction

    function [31:0] MOV_imm; input [3:0] Rd; input [7:0] imm8;
        MOV_imm = arm_dp_imm(4'b1110,4'b1101,1'b0,4'b0000,Rd,4'b0000,imm8); endfunction
    function [31:0] ADD_imm; input [3:0] Rd,Rn; input [7:0] imm8;
        ADD_imm = arm_dp_imm(4'b1110,4'b0100,1'b0,Rn,Rd,4'b0000,imm8); endfunction
    function [31:0] SUB_imm; input [3:0] Rd,Rn; input [7:0] imm8;
        SUB_imm = arm_dp_imm(4'b1110,4'b0010,1'b0,Rn,Rd,4'b0000,imm8); endfunction
    function [31:0] ADD_reg; input [3:0] Rd,Rn,Rm;
        ADD_reg = arm_dp_reg(4'b1110,4'b0100,1'b0,Rn,Rd,5'b00000,2'b00,Rm); endfunction
    function [31:0] CMP_reg; input [3:0] Rn,Rm;
        CMP_reg = arm_dp_reg(4'b1110,4'b1010,1'b1,Rn,4'b0000,5'b00000,2'b00,Rm); endfunction
    function [31:0] CMP_imm; input [3:0] Rn; input [7:0] imm8;
        CMP_imm = arm_dp_imm(4'b1110,4'b1010,1'b1,Rn,4'b0000,4'b0000,imm8); endfunction

    function [31:0] LDR_imm; input [3:0] Rd,Rn; input [11:0] off;
        LDR_imm = {4'b1110, 8'b01011001, Rn, Rd, off}; endfunction
    function [31:0] STR_imm; input [3:0] Rd,Rn; input [11:0] off;
        STR_imm = {4'b1110, 8'b01011000, Rn, Rd, off}; endfunction
    function [31:0] B_cond; input [3:0] cond; input [23:0] imm24;
        B_cond = {cond, 3'b101, 1'b0, imm24}; endfunction

    task write_imem; input [8:0] addr; input [31:0] data; begin
        @(negedge clk); intf_wen_imem=1; intf_addr_imem=addr; intf_data_imem=data;
        @(negedge clk); intf_wen_imem=0; end endtask
    task write_dmem; input [7:0] addr; input [63:0] data; begin
        @(negedge clk); web=1; addrb=addr; dinb=data;
        @(negedge clk); web=0; end endtask

    integer pass_cnt, fail_cnt;
    task check_dmem; input [7:0] addr; input [63:0] exp; input [8*50-1:0] name;
        reg [63:0] act; begin act=uut.u_mem.mem[addr];
        if(act===exp) begin $display("  [PASS] %0s: DMEM[%0d] = %0d",name,addr,act); pass_cnt=pass_cnt+1; end
        else begin $display("  [FAIL] %0s: DMEM[%0d] = %0d (expected %0d)",name,addr,act,exp); fail_cnt=fail_cnt+1; end
    end endtask

    // ================================================================
    // Bubble sort program loader
    //
    // The sort program is 20 instructions. It uses:
    //   r6 = base address (set before calling)
    //   r7 = N (array size, set before calling)
    //   r8 = N-1 (computed)
    //   r0 = i (outer index)
    //   r1 = j (inner index)
    //   r2 = array[i] value
    //   r3 = array[j] value
    //   r4 = addr of array[i] = base + i
    //   r5 = addr of array[j] = base + j
    //
    //  Offset  Instruction                  Comment
    //  +0      SUB r8, r7, #1              N-1
    //  +1      MOV r0, #0                  i = 0
    //  +2 (outer_loop):
    //          ADD r1, r0, #1              j = i + 1
    //  +3 (inner_loop):
    //          ADD r4, r6, r0              addr_i = base + i
    //  +4      ADD r5, r6, r1              addr_j = base + j
    //  +5      LDR r2, [r4]               r2 = array[i]
    //  +6      LDR r3, [r5]               r3 = array[j]
    //  +7      CMP r2, r3                 compare
    //  +8      BLE no_swap                if array[i] <= array[j], skip
    //  +9      STR r3, [r4]               array[i] = array[j] (smaller)
    //  +10     STR r2, [r5]               array[j] = array[i] (larger)
    //  +11 (no_swap):
    //          ADD r1, r1, #1              j++
    //  +12     CMP r1, r7                 j vs N
    //  +13     BLT inner_loop             if j < N, continue inner
    //  +14     ADD r0, r0, #1              i++
    //  +15     CMP r0, r8                 i vs N-1
    //  +16     BLT outer_loop             if i < N-1, continue outer
    //  +17     NOP                        (done)
    //  +18     NOP
    //
    // Branch offsets (base_word = starting word address):
    //   BLE no_swap: at offset +8 (byte +0x20), ARM_PC = +0x28
    //     target = offset +11 (byte +0x2C)
    //     imm24 = (0x2C - 0x28)/4 = 1
    //
    //   BLT inner_loop: at offset +13 (byte +0x34), ARM_PC = +0x3C
    //     target = offset +3 (byte +0x0C)
    //     imm24 = (0x0C - 0x3C)/4 = -12 = 24'hFFFFF4
    //
    //   BLT outer_loop: at offset +16 (byte +0x40), ARM_PC = +0x48
    //     target = offset +2 (byte +0x08)
    //     imm24 = (0x08 - 0x48)/4 = -16 = 24'hFFFFF0
    // ================================================================

    task load_sort_program;
        input [8:0] base_word;  // IMEM word address to start loading
        input [7:0] base_addr;  // DMEM base address (loaded into r6)
        input [7:0] arr_size;   // N (loaded into r7)
        begin
            write_imem(base_word + 0,  SUB_imm(4'd8, 4'd7, 8'd1));         // r8 = N-1
            write_imem(base_word + 1,  MOV_imm(4'd0, 8'd0));               // i = 0
            // outer_loop:
            write_imem(base_word + 2,  ADD_imm(4'd1, 4'd0, 8'd1));         // j = i+1
            // inner_loop:
            write_imem(base_word + 3,  ADD_reg(4'd4, 4'd6, 4'd0));         // addr_i = base+i
            write_imem(base_word + 4,  ADD_reg(4'd5, 4'd6, 4'd1));         // addr_j = base+j
            write_imem(base_word + 5,  LDR_imm(4'd2, 4'd4, 12'd0));       // r2 = array[i]
            write_imem(base_word + 6,  LDR_imm(4'd3, 4'd5, 12'd0));       // r3 = array[j]
            write_imem(base_word + 7,  CMP_reg(4'd2, 4'd3));              // compare
            write_imem(base_word + 8,  B_cond(4'b1101, 24'h000001));      // BLE no_swap (+1)
            write_imem(base_word + 9,  STR_imm(4'd3, 4'd4, 12'd0));      // array[i] = smaller
            write_imem(base_word + 10, STR_imm(4'd2, 4'd5, 12'd0));      // array[j] = larger
            // no_swap:
            write_imem(base_word + 11, ADD_imm(4'd1, 4'd1, 8'd1));        // j++
            write_imem(base_word + 12, CMP_reg(4'd1, 4'd7));             // j vs N
            write_imem(base_word + 13, B_cond(4'b1011, 24'hFFFFF4));     // BLT inner (-12)
            write_imem(base_word + 14, ADD_imm(4'd0, 4'd0, 8'd1));        // i++
            write_imem(base_word + 15, CMP_reg(4'd0, 4'd8));             // i vs N-1
            write_imem(base_word + 16, B_cond(4'b1011, 24'hFFFFF0));     // BLT outer (-16)
            write_imem(base_word + 17, 32'd0);                            // NOP
            write_imem(base_word + 18, 32'd0);                            // NOP
        end
    endtask

    // Load MOV r6,#base; MOV r7,#N before the sort code
    task load_sort_setup;
        input [8:0] base_word;
        input [7:0] base_addr;
        input [7:0] arr_size;
        begin
            write_imem(base_word + 0, MOV_imm(4'd6, base_addr));  // r6 = base
            write_imem(base_word + 1, MOV_imm(4'd7, arr_size));   // r7 = N
            load_sort_program(base_word + 2, base_addr, arr_size);
        end
    endtask

    // ================================================================
    // Main Test
    // ================================================================
    integer cyc;

    initial begin
        $display("================================================================");
        $display("  FGMT Incremental Testbench - Level 4");
        $display("  Hand-Written Bubble Sort (5 elements, 4 threads)");
        $display("================================================================");

        clk=0; rst=1; intf_wen_imem=0; intf_addr_imem=0; intf_data_imem=0;
        web=0; dinb=0; addrb=0; pass_cnt=0; fail_cnt=0;
        #50; rst=0; #10;

        // ============================================================
        // Load sort programs (setup + sort = 2 + 19 = 21 words each)
        // ============================================================
        $display("\nLoading Thread 0: sort DMEM[200..204] = {50,10,40,20,30}");
        load_sort_setup(9'd0, 8'd200, 8'd5);

        $display("Loading Thread 1: sort DMEM[210..214] = {5,3,1,4,2}");
        load_sort_setup(9'd128, 8'd210, 8'd5);

        $display("Loading Thread 2: sort DMEM[220..224] = {1,2,3,4,5} (already sorted)");
        load_sort_setup(9'd256, 8'd220, 8'd5);

        $display("Loading Thread 3: sort DMEM[230..234] = {5,4,3,2,1} (reverse)");
        load_sort_setup(9'd384, 8'd230, 8'd5);

        // ============================================================
        // Pre-load DMEM arrays
        // ============================================================
        $display("Pre-loading arrays into DMEM...");
        // Thread 0: {50,10,40,20,30}
        write_dmem(8'd200, 64'd50);
        write_dmem(8'd201, 64'd10);
        write_dmem(8'd202, 64'd40);
        write_dmem(8'd203, 64'd20);
        write_dmem(8'd204, 64'd30);
        // Thread 1: {5,3,1,4,2}
        write_dmem(8'd210, 64'd5);
        write_dmem(8'd211, 64'd3);
        write_dmem(8'd212, 64'd1);
        write_dmem(8'd213, 64'd4);
        write_dmem(8'd214, 64'd2);
        // Thread 2: {1,2,3,4,5} (sorted)
        write_dmem(8'd220, 64'd1);
        write_dmem(8'd221, 64'd2);
        write_dmem(8'd222, 64'd3);
        write_dmem(8'd223, 64'd4);
        write_dmem(8'd224, 64'd5);
        // Thread 3: {5,4,3,2,1} (reverse)
        write_dmem(8'd230, 64'd5);
        write_dmem(8'd231, 64'd4);
        write_dmem(8'd232, 64'd3);
        write_dmem(8'd233, 64'd2);
        write_dmem(8'd234, 64'd1);

        // ============================================================
        // Reset and Execute
        // ============================================================
        $display("\nResetting and executing...");
        rst=1; #30; rst=0;

        // Bubble sort N=5: outer 4 iters, inner avg ~2.5, each inner body ~11 insts
        // ~4 * 2.5 * 11 * 4(thread spacing) ? 440 cycles
        // Use 600 for generous margin
        for(cyc=0; cyc<600; cyc=cyc+1) @(posedge clk);

        // ============================================================
        // Check Results
        // ============================================================
        $display("\n================================================================");
        $display("  RESULTS - Thread 0: {50,10,40,20,30} -> {10,20,30,40,50}");
        $display("================================================================");
        check_dmem(8'd200, 64'd10, "array[0]");
        check_dmem(8'd201, 64'd20, "array[1]");
        check_dmem(8'd202, 64'd30, "array[2]");
        check_dmem(8'd203, 64'd40, "array[3]");
        check_dmem(8'd204, 64'd50, "array[4]");

        $display("\n================================================================");
        $display("  RESULTS - Thread 1: {5,3,1,4,2} -> {1,2,3,4,5}");
        $display("================================================================");
        check_dmem(8'd210, 64'd1, "array[0]");
        check_dmem(8'd211, 64'd2, "array[1]");
        check_dmem(8'd212, 64'd3, "array[2]");
        check_dmem(8'd213, 64'd4, "array[3]");
        check_dmem(8'd214, 64'd5, "array[4]");

        $display("\n================================================================");
        $display("  RESULTS - Thread 2: {1,2,3,4,5} -> {1,2,3,4,5} (no change)");
        $display("================================================================");
        check_dmem(8'd220, 64'd1, "array[0]");
        check_dmem(8'd221, 64'd2, "array[1]");
        check_dmem(8'd222, 64'd3, "array[2]");
        check_dmem(8'd223, 64'd4, "array[3]");
        check_dmem(8'd224, 64'd5, "array[4]");

        $display("\n================================================================");
        $display("  RESULTS - Thread 3: {5,4,3,2,1} -> {1,2,3,4,5} (worst case)");
        $display("================================================================");
        check_dmem(8'd230, 64'd1, "array[0]");
        check_dmem(8'd231, 64'd2, "array[1]");
        check_dmem(8'd232, 64'd3, "array[2]");
        check_dmem(8'd233, 64'd4, "array[3]");
        check_dmem(8'd234, 64'd5, "array[4]");

        // Summary
        $display("\n================================================================");
        $display("  SUMMARY:  %0d PASSED,  %0d FAILED", pass_cnt, fail_cnt);
        $display("================================================================");
        if(fail_cnt==0) $display("  >>> ALL LEVEL 4 TESTS PASSED ? BUBBLE SORT WORKS! <<<");
        else $display("  >>> SOME TESTS FAILED <<<");
        $display("");
        #50; $finish;
    end

endmodule