`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// SUPER VERBOSE DEBUG TB (FIXED INIT)
//
// Fixes:
//  - Set T0 SP/LR AFTER rst deassert (so reset doesn't wipe it)
//  - Force T1/T2/T3 PCs to their NOP regions (0x200/0x400/0x600 bytes)
//  - Keep IMEM NOP fill + overwrite T0 program
//
// Debug:
//  - Print first ~80 cycles: PCs for all 4 threads
//  - T0-ID trace (pc/inst/ctrl/operands/imm/CPSR)
//  - Branch trace
//  - DMEM store/load trace with thread + idx, warn if non-T0 writes stack region
//  - WB trace (warn on X)
//  - Periodic reg dump
//  - Post-run DMEM dump
//////////////////////////////////////////////////////////////////////////////////
module processor_tb;

    reg         clk, rst;

    // IMEM Port B ? PCI interface
    reg         intf_wen_imem;
    reg  [8:0]  intf_addr_imem;
    reg  [31:0] intf_data_imem;
    wire [31:0] intf_dout_imem;

    // DMEM Port B ? PCI interface
    reg         web;
    reg  [63:0] dinb;
    reg  [7:0]  addrb;
    wire [63:0] doutb;

    wire [3:0]  dbg_cpsr_0, dbg_cpsr_1, dbg_cpsr_2, dbg_cpsr_3;
    wire [1:0]  dbg_thread_id;

    localparam [31:0] NOP32 = 32'hE1A00000;

    // Debug knobs
    localparam integer T0_ID_PRINT_LIMIT   = 20000;
    localparam integer MAX_RUN_CYCLES      = 80000;
    localparam integer REG_DUMP_PERIOD     = 200;
    localparam integer EARLY_PC_PRINT_CYC  = 80;

    reg [63:0] tmp64;

    // DUT
    processor dut (
        .clk(clk),
        .rst(rst),
        .intf_wen_imem(intf_wen_imem),
        .intf_addr_imem(intf_addr_imem),
        .intf_data_imem(intf_data_imem),
        .intf_dout_imem(intf_dout_imem),
        .web(web),
        .dinb(dinb),
        .addrb(addrb),
        .doutb(doutb),
        .dbg_cpsr_0(dbg_cpsr_0),
        .dbg_cpsr_1(dbg_cpsr_1),
        .dbg_cpsr_2(dbg_cpsr_2),
        .dbg_cpsr_3(dbg_cpsr_3),
        .dbg_thread_id(dbg_thread_id)
    );

    // Clock
    initial clk = 0;
    always #5 clk = ~clk;

    // ---------------- Tasks ----------------
    task write_imem;
        input [8:0]  addr;
        input [31:0] data;
    begin
        @(negedge clk);
        intf_wen_imem  = 1;
        intf_addr_imem = addr;
        intf_data_imem = data;
        @(negedge clk);
        intf_wen_imem  = 0;
    end
    endtask

    task write_dmem;
        input [7:0]  addr;
        input [63:0] data;
    begin
        @(negedge clk);
        web   = 1;
        addrb = addr;
        dinb  = data;
        @(negedge clk);
        web   = 0;

        if (addr == 8'd112 || addr <= 8'd40)
            $display("  [TB-DMEM-W] idx=0x%0h data=0x%h", addr, data);
    end
    endtask

    task read_dmem;
        input  [7:0]   addr;
        output [63:0]  data;
    begin
        @(negedge clk);
        addrb = addr;
        web   = 0;
        @(negedge clk);
        data = doutb;
    end
    endtask

    task dump_dmem_range;
        input [7:0] start_idx;
        input [7:0] end_idx;
        input [7:0] step;
        integer k;
    begin
        $display("  [DMEM-DUMP] idx 0x%0h .. 0x%0h step %0d", start_idx, end_idx, step);
        for (k = start_idx; k <= end_idx; k = k + step) begin
            $display("    DMEM[0x%0h] = 0x%h", k[7:0], dut.u_mem.mem[k[7:0]]);
        end
    end
    endtask

    task dump_regs_t0;
    begin
        $display("  [T0-REGS] r0=%h r1=%h r2=%h r3=%h  r11(fp)=%h r12(ip)=%h r13(sp)=%h r14(lr)=%h",
            dut.u_id.register_file[0],
            dut.u_id.register_file[1],
            dut.u_id.register_file[2],
            dut.u_id.register_file[3],
            dut.u_id.register_file[11],
            dut.u_id.register_file[12],
            dut.u_id.register_file[13],
            dut.u_id.register_file[14]
        );
    end
    endtask

    task wait_t0_pc;
        input  [10:0] target_pc;
        input  integer max_cycles;
        output integer hit_cycle;
        integer c;
    begin
        hit_cycle = -1;
        for (c = 0; c < max_cycles; c = c + 1) begin
            @(posedge clk);
            if (dbg_thread_id == 2'd0 && dut.u_if.pc[0] == target_pc) begin
                hit_cycle = c;
                c = max_cycles;
            end
        end
    end
    endtask

    // stack array slots expected when SP starts at 240:
    function is_stack_slot;
        input [7:0] a;
    begin
        if (a == 8'd180 || a == 8'd184 || a == 8'd188 || a == 8'd192 ||
            a == 8'd196 || a == 8'd200 || a == 8'd204 || a == 8'd208 ||
            a == 8'd212 || a == 8'd216)
            is_stack_slot = 1'b1;
        else
            is_stack_slot = 1'b0;
    end
    endfunction

    // ---------------- Check task ----------------
    integer pass = 0, fail = 0;

    task check_dmem_readback;
        input [7:0]  addr;
        input [63:0] expected;
        input [8*60-1:0] name;
        reg [63:0] readval;
    begin
        read_dmem(addr, readval);
        if (readval === expected) begin
            $display("  [PASS] %0s : DMEM[0x%0h] = 0x%h", name, addr, readval);
            pass = pass + 1;
        end else begin
            $display("  [FAIL] %0s : DMEM[0x%0h] = 0x%h (expected 0x%h)", name, addr, readval, expected);
            fail = fail + 1;
        end
    end
    endtask

    // ---------------- Monitors ----------------
    integer cyc;
    initial cyc = 0;

    always @(posedge clk) begin
        if (rst) cyc <= 0;
        else begin
            cyc <= cyc + 1;

            // Early PC visibility: confirm threads are in different code regions
            if (cyc < EARLY_PC_PRINT_CYC) begin
                $display("[PCs] C%0d GTID=%0d pc0=%h pc1=%h pc2=%h pc3=%h",
                    cyc, dbg_thread_id, dut.u_if.pc[0], dut.u_if.pc[1], dut.u_if.pc[2], dut.u_if.pc[3]);
            end

            // T0-ID trace
            if ((cyc < T0_ID_PRINT_LIMIT) && (dut.ifid_thread_id == 2'd0)) begin
                $display("[T0-ID] C%0d PC=%h INST=%h | WRegEn=%b Wdst=%0d WMemEn=%b RMemEn=%b mem2reg=%b alusrc=%b ALUop=%b setF=%b | R1=%h R2=%h imm=%h | BR=%b target=%h | CPSR0(NZCV)=%b%b%b%b",
                    cyc,
                    dut.ifid_pc,
                    dut.ifid_inst,
                    dut.id_WRegEn, dut.id_WReg1,
                    dut.id_WMemEn, dut.id_RMemEn, dut.id_ctrl_mem2reg,
                    dut.id_alusrc, dut.id_ALU_op, dut.id_set_flags,
                    dut.id_R1, dut.id_R2, dut.id_sign_ext,
                    dut.ctrl_branch, dut.branch_addr,
                    dbg_cpsr_0[3], dbg_cpsr_0[2], dbg_cpsr_0[1], dbg_cpsr_0[0]
                );
                $display("        [T0-KEYREG] fp=%h ip=%h sp=%h lr=%h",
                    dut.u_id.register_file[11],
                    dut.u_id.register_file[12],
                    dut.u_id.register_file[13],
                    dut.u_id.register_file[14]
                );
            end

            // Branch trace
            if (dut.ctrl_branch) begin
                $display("[BRANCH] C%0d T(ifid)=%0d IFID_PC=%h INST=%h -> target=%h | CPSR0=%b%b%b%b",
                    cyc, dut.ifid_thread_id, dut.ifid_pc, dut.ifid_inst, dut.branch_addr,
                    dbg_cpsr_0[3], dbg_cpsr_0[2], dbg_cpsr_0[1], dbg_cpsr_0[0]
                );
            end

            // MEM stage store (address alignment note: mem_skip matches u_mem latency)
            if (dut.mem_WMemEn) begin
                $display("[DMEM-W] C%0d T=%0d idx(alu)=0x%0h idx(skip)=0x%0h addr(skip)=0x%h data=0x%h%s",
                    cyc,
                    dut.mem_thread_id,
                    dut.mem_alu_result[7:0],
                    dut.mem_skip[7:0],
                    dut.mem_skip,
                    dut.mem_write_data,
                    (is_stack_slot(dut.mem_skip[7:0]) ? " <= STACK SLOT" : "")
                );

                if (is_stack_slot(dut.mem_skip[7:0]) && (dut.mem_thread_id != 2'd0)) begin
                    $display("        [!!! CORRUPTION !!!] Non-T0 thread wrote stack array slot! T=%0d idx=0x%0h",
                        dut.mem_thread_id, dut.mem_skip[7:0]);
                end
                if (^dut.mem_write_data === 1'bX) begin
                    $display("        [WARN] STORE DATA HAS X !!! idx=0x%0h", dut.mem_skip[7:0]);
                end
            end

            // MEM stage load (prints both alu idx and skip idx)
            if (dut.mem_RMemEn) begin
                $display("[DMEM-R] C%0d T=%0d idx(alu)=0x%0h idx(skip)=0x%0h addr(skip)=0x%h dout=0x%h",
                    cyc,
                    dut.mem_thread_id,
                    dut.mem_alu_result[7:0],
                    dut.mem_skip[7:0],
                    dut.mem_skip,
                    dut.mem_data_out
                );
                if (^dut.mem_data_out === 1'bX) begin
                    $display("        [WARN] LOAD DATA HAS X !!! idx=0x%0h", dut.mem_skip[7:0]);
                end
            end

            // WB trace
            if (dut.wb_wen) begin
                $display("[WB] C%0d T=%0d WREG=%0d WDATA=0x%h (mem2reg=%b)",
                    cyc, dut.wb_thread_id, dut.wb_waddr, dut.wb_data, dut.wb_ctrl_mem2reg);
                if (^dut.wb_data === 1'bX) $display("     [WARN] WB DATA HAS X -> reg %0d", dut.wb_waddr);
            end

            // Periodic T0 regs
            if ((cyc % REG_DUMP_PERIOD) == 0) begin
                $display("[PERIODIC] C%0d CPSR0(NZCV)=%b%b%b%b",
                    cyc, dbg_cpsr_0[3], dbg_cpsr_0[2], dbg_cpsr_0[1], dbg_cpsr_0[0]);
                dump_regs_t0();
            end
        end
    end

    // ---------------- Main ----------------
    integer i;
    integer hit;

    initial begin
        $display("========================================================");
        $display("  Bubble Sort TB (SUPER VERBOSE) ? fixed init timing + PC offsets");
        $display("========================================================");

        // Hold reset during programming
        rst = 1;
        intf_wen_imem = 0; intf_addr_imem = 0; intf_data_imem = 0;
        web = 0; dinb = 0; addrb = 0;

        repeat (5) @(negedge clk);

        // ---------------- Phase 1: IMEM init + program load ----------------
        $display("\nPhase 1: Initializing IMEM (NOP fill) + loading program...");
        for (i = 0; i < 512; i = i + 1)
            write_imem(i[8:0], NOP32);

        // Thread 0 program: words 0..92 (unchanged)
        write_imem(9'd0  , 32'hE24DD008);
        write_imem(9'd1  , 32'hE58DB000);
        write_imem(9'd2  , 32'hE58DE004);
        write_imem(9'd3  , 32'hE28DB004);
        write_imem(9'd4  , 32'hE24DD038);
        write_imem(9'd5  , 32'hE59F3154);
        write_imem(9'd6  , 32'hE24BC038);
        write_imem(9'd7  , 32'hE1A0E003);
        write_imem(9'd8  , 32'hE59E0000);
        write_imem(9'd9  , 32'hE59E1004);
        write_imem(9'd10 , 32'hE59E2008);
        write_imem(9'd11 , 32'hE59E300C);
        write_imem(9'd12 , 32'hE28EE010);
        write_imem(9'd13 , 32'hE58C0000);
        write_imem(9'd14 , 32'hE58C1004);
        write_imem(9'd15 , 32'hE58C2008);
        write_imem(9'd16 , 32'hE58C300C);
        write_imem(9'd17 , 32'hE28CC010);
        write_imem(9'd18 , 32'hE59E0000);
        write_imem(9'd19 , 32'hE59E1004);
        write_imem(9'd20 , 32'hE59E2008);
        write_imem(9'd21 , 32'hE59E300C);
        write_imem(9'd22 , 32'hE28EE010);
        write_imem(9'd23 , 32'hE58C0000);
        write_imem(9'd24 , 32'hE58C1004);
        write_imem(9'd25 , 32'hE58C2008);
        write_imem(9'd26 , 32'hE58C300C);
        write_imem(9'd27 , 32'hE28CC010);
        write_imem(9'd28 , 32'hE59E0000);
        write_imem(9'd29 , 32'hE59E1004);
        write_imem(9'd30 , 32'hE58C0000);
        write_imem(9'd31 , 32'hE58C1004);
        write_imem(9'd32 , 32'hE3A03000);
        write_imem(9'd33 , 32'hE50B3008);
        write_imem(9'd34 , 32'hEA00002E);
        write_imem(9'd35 , 32'hE51B3008);
        write_imem(9'd36 , 32'hE2833001);
        write_imem(9'd37 , 32'hE50B300C);
        write_imem(9'd38 , 32'hEA000024);
        write_imem(9'd39 , 32'hE51B300C);
        write_imem(9'd40 , 32'hE1A03103);
        write_imem(9'd41 , 32'hE2433004);
        write_imem(9'd42 , 32'hE083300B);
        write_imem(9'd43 , 32'hE5132034);
        write_imem(9'd44 , 32'hE51B3008);
        write_imem(9'd45 , 32'hE1A03103);
        write_imem(9'd46 , 32'hE2433004);
        write_imem(9'd47 , 32'hE083300B);
        write_imem(9'd48 , 32'hE5133034);
        write_imem(9'd49 , 32'hE1520003);
        write_imem(9'd50 , 32'hAA000015);
        write_imem(9'd51 , 32'hE51B300C);
        write_imem(9'd52 , 32'hE1A03103);
        write_imem(9'd53 , 32'hE2433004);
        write_imem(9'd54 , 32'hE083300B);
        write_imem(9'd55 , 32'hE5133034);
        write_imem(9'd56 , 32'hE50B3010);
        write_imem(9'd57 , 32'hE51B3008);
        write_imem(9'd58 , 32'hE1A03103);
        write_imem(9'd59 , 32'hE2433004);
        write_imem(9'd60 , 32'hE083300B);
        write_imem(9'd61 , 32'hE5132034);
        write_imem(9'd62 , 32'hE51B300C);
        write_imem(9'd63 , 32'hE1A03103);
        write_imem(9'd64 , 32'hE2433004);
        write_imem(9'd65 , 32'hE083300B);
        write_imem(9'd66 , 32'hE5032034);
        write_imem(9'd67 , 32'hE51B3008);
        write_imem(9'd68 , 32'hE1A03103);
        write_imem(9'd69 , 32'hE2433004);
        write_imem(9'd70 , 32'hE083300B);
        write_imem(9'd71 , 32'hE51B2010);
        write_imem(9'd72 , 32'hE5032034);
        write_imem(9'd73 , 32'hE51B300C);
        write_imem(9'd74 , 32'hE2833001);
        write_imem(9'd75 , 32'hE50B300C);
        write_imem(9'd76 , 32'hE51B300C);
        write_imem(9'd77 , 32'hE3530009);
        write_imem(9'd78 , 32'hDAFFFFD7);
        write_imem(9'd79 , 32'hE51B3008);
        write_imem(9'd80 , 32'hE2833001);
        write_imem(9'd81 , 32'hE50B3008);
        write_imem(9'd82 , 32'hE51B3008);
        write_imem(9'd83 , 32'hE3530009);
        write_imem(9'd84 , 32'hDAFFFFCD);
        write_imem(9'd85 , 32'hE3A03000);
        write_imem(9'd86 , 32'hE1A00003);
        write_imem(9'd87 , 32'hE24BD004);
        write_imem(9'd88 , 32'hE59DB000);
        write_imem(9'd89 , 32'hE59DE004);
        write_imem(9'd90 , 32'hE28DD008);
        write_imem(9'd91 , 32'hE12FFF1E);
        write_imem(9'd92 , 32'h00000000);

        $display("  Pre-loading DMEM...");
        write_dmem(8'd112, 64'd0); // base ptr used by PC-relative load
        write_dmem(8'd0,  64'h0000000000000143);
        write_dmem(8'd4,  64'h000000000000007B);
        write_dmem(8'd8,  64'hFFFFFFFFFFFFFE39);
        write_dmem(8'd12, 64'h0000000000000002);
        write_dmem(8'd16, 64'h0000000000000062);
        write_dmem(8'd20, 64'h000000000000007D);
        write_dmem(8'd24, 64'h000000000000000A);
        write_dmem(8'd28, 64'h0000000000000041);
        write_dmem(8'd32, 64'hFFFFFFFFFFFFFFC8);
        write_dmem(8'd36, 64'h0000000000000000);

        read_dmem(8'd112, tmp64); $display("  [TB-CHECK] DMEM[112]=0x%h", tmp64);

        // ---------------- Phase 2: RELEASE RESET FIRST, THEN INIT STATE ----------------
        $display("\nPhase 2: Deassert reset, then init SP/LR + PCs (so reset won't wipe them)");

        @(negedge clk);
        rst = 0;          // deassert reset first

        #1;               // still before next posedge
        // Thread 0 init
        dut.u_id.register_file[13] = 64'd240; // SP
        dut.u_id.register_file[14] = 64'd364; // LR = 0x16C self-loop at end

        // Force other threads to NOP regions (byte addresses)
        dut.u_if.pc[0] = 11'h000;
        dut.u_if.pc[1] = 11'h200;
        dut.u_if.pc[2] = 11'h400;
        dut.u_if.pc[3] = 11'h600;

        $display("  [TB-INIT] After rst=0: set T0 SP=240 LR=364, set PC1/2/3=0x200/0x400/0x600");
        dump_regs_t0();

        // ---------------- Run until T0 reaches bx lr @ 0x16C ----------------
        wait_t0_pc(11'h16C, MAX_RUN_CYCLES, hit);
        if (hit < 0) begin
            $display("  [FAIL] Timeout: T0 never reached PC=0x16C.");
            $display("  Dumping DMEM around source + stack...");
            dump_dmem_range(8'd0,   8'd40,  8'd4);
            dump_dmem_range(8'd160, 8'd224, 8'd4);
            $stop;
        end
        $display("  [DONE] Detected T0 at PC=0x16C. wait_cycles=%0d", hit);

        repeat (64) @(posedge clk);

        $display("\n[POST] DMEM dump (source 0..40 step 4):");
        dump_dmem_range(8'd0, 8'd40, 8'd4);

        $display("\n[POST] DMEM dump (stack region 160..224 step 4):");
        dump_dmem_range(8'd160, 8'd224, 8'd4);

        // ---------------- Final checks ----------------
        $display("\n--- Final Memory Check: Sorted Stack Array (expects SP start=240) ---");

        check_dmem_readback(8'd180, 64'hFFFFFFFFFFFFFE39, "array[0] = -455");
        check_dmem_readback(8'd184, 64'hFFFFFFFFFFFFFFC8, "array[1] = -56");
        check_dmem_readback(8'd188, 64'h0000000000000000, "array[2] = 0");
        check_dmem_readback(8'd192, 64'h0000000000000002, "array[3] = 2");
        check_dmem_readback(8'd196, 64'h000000000000000A, "array[4] = 10");
        check_dmem_readback(8'd200, 64'h0000000000000041, "array[5] = 65");
        check_dmem_readback(8'd204, 64'h0000000000000062, "array[6] = 98");
        check_dmem_readback(8'd208, 64'h000000000000007B, "array[7] = 123");
        check_dmem_readback(8'd212, 64'h000000000000007D, "array[8] = 125");
        check_dmem_readback(8'd216, 64'h0000000000000143, "array[9] = 323");

        $display("\n========================================================");
        $display("  %0d PASSED, %0d FAILED", pass, fail);
        $display("========================================================");
        if (fail == 0) $display("  >>> BUBBLE SORT SUCCESSFUL <<<");
        $stop;
    end

endmodule