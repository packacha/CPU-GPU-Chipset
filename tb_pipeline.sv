`timescale 1ns / 1ps

module tb_pipeline;

// =====================
// DUT signals
// =====================
logic clk, rst;
logic        intf_wen_imem;
logic  [8:0] intf_addr_imem;
logic [31:0] intf_data_imem;
logic        web;
logic [63:0] dinb;
logic  [7:0] addrb;

pipeline_top dut(
    .clk(clk),
    .rst(rst),
    .intf_wen_imem(intf_wen_imem),
    .intf_addr_imem(intf_addr_imem),
    .intf_data_imem(intf_data_imem),
    .web(web),
    .dinb(dinb),
    .addrb(addrb)
);

// =====================
// Clock
// =====================
always #5 clk = ~clk;

// =====================
// Load instruction memory task
// =====================
task automatic load_imem(input logic [8:0] addr, input logic [31:0] data);
    @(negedge clk);
    intf_wen_imem  = 1;
    intf_addr_imem = addr;
    intf_data_imem = data;
    @(negedge clk);
    intf_wen_imem  = 0;
endtask

// =====================
// Load data memory task
// =====================
task automatic load_dmem(input logic [7:0] addr, input logic [63:0] data);
    @(negedge clk);
    web   = 1;
    addrb = addr;
    dinb  = data;
    @(negedge clk);
    web   = 0;
endtask

// =====================
// Main
// =====================
int pass_count;
int fail_count;

initial begin
    // variables
    longint signed expected [10];
    longint signed got;
    int i;
    expected[0] = -455;
    expected[1] = -56;
    expected[2] = 0;
    expected[3] = 2;
    expected[4] = 10;
    expected[5] = 65;
    expected[6] = 98;
    expected[7] = 123;
    expected[8] = 125;
    expected[9] = 323;

    // init
    clk            = 0;
    rst            = 1;
    intf_wen_imem  = 0;
    intf_addr_imem = 0;
    intf_data_imem = 0;
    web            = 0;
    dinb           = 0;
    addrb          = 0;

    @(negedge clk);

    // =====================
    // Load instruction memory
    // =====================
    // 0x000: ADDI r0,r0,r1,1
    load_imem(9'h000, 32'h30010001);
    // 0x001: ADDI r0,r0,r15,0
    load_imem(9'h001, 32'h3000F000);
    // 0x002: ADDI r0,r0,r2,0
    load_imem(9'h002, 32'h30020000);

    // OUTER_CHECK
    // 0x003: ADDI r0,r0,r7,8
    load_imem(9'h003, 32'h30070008);
    // 0x004~006: NOP x3
    load_imem(9'h004, 32'h00000000);
    load_imem(9'h005, 32'h00000000);
    load_imem(9'h006, 32'h00000000);
    // 0x007: SLT r2,r7,r8,0   → r8 = (i < 8)?1:0
    load_imem(9'h007, 32'hA2780000);
    // 0x008~00A: NOP x3
    load_imem(9'h008, 32'h00000000);
    load_imem(9'h009, 32'h00000000);
    load_imem(9'h00A, 32'h00000000);
    // 0x00B: BEQZ r8,.L_done  imm=51
    load_imem(9'h00B, 32'h88000033);
    // 0x00C: ADDI r2,r0,r3,1  → r3 = i+1
    load_imem(9'h00C, 32'h32030001);

    // INNER_CHECK
    // 0x00D: ADDI r0,r0,r7,9
    load_imem(9'h00D, 32'h30070009);
    // 0x00E~010: NOP x3
    load_imem(9'h00E, 32'h00000000);
    load_imem(9'h00F, 32'h00000000);
    load_imem(9'h010, 32'h00000000);
    // 0x011: SLT r3,r7,r8,0   → r8 = (j < 9)?1:0
    load_imem(9'h011, 32'hA3780000);
    // 0x012~014: NOP x3
    load_imem(9'h012, 32'h00000000);
    load_imem(9'h013, 32'h00000000);
    load_imem(9'h014, 32'h00000000);
    // 0x015: BEQZ r8,.L_outer_inc  imm=36
    load_imem(9'h015, 32'h88000024);

    // addr_i = base + i*4
    // 0x016: SLL r2,r0,r9,2
    load_imem(9'h016, 32'hB2090002);
    // 0x017~019: NOP x3
    load_imem(9'h017, 32'h00000000);
    load_imem(9'h018, 32'h00000000);
    load_imem(9'h019, 32'h00000000);
    // 0x01A: ADD r9,r15,r9,0
    load_imem(9'h01A, 32'h19F90000);
    // 0x01B~01D: NOP x3
    load_imem(9'h01B, 32'h00000000);
    load_imem(9'h01C, 32'h00000000);
    load_imem(9'h01D, 32'h00000000);
    // 0x01E: LW r9,r0,r4,0
    load_imem(9'h01E, 32'h69040000);
    // 0x01F~021: NOP x3
    load_imem(9'h01F, 32'h00000000);
    load_imem(9'h020, 32'h00000000);
    load_imem(9'h021, 32'h00000000);

    // addr_j = base + j*4
    // 0x022: SLL r3,r0,r10,2
    load_imem(9'h022, 32'hB30A0002);
    // 0x023~025: NOP x3
    load_imem(9'h023, 32'h00000000);
    load_imem(9'h024, 32'h00000000);
    load_imem(9'h025, 32'h00000000);
    // 0x026: ADD r10,r15,r10,0
    load_imem(9'h026, 32'h1AFA0000);
    // 0x027~029: NOP x3
    load_imem(9'h027, 32'h00000000);
    load_imem(9'h028, 32'h00000000);
    load_imem(9'h029, 32'h00000000);
    // 0x02A: LW r10,r0,r5,0
    load_imem(9'h02A, 32'h6A050000);
    // 0x02B~02D: NOP x3
    load_imem(9'h02B, 32'h00000000);
    load_imem(9'h02C, 32'h00000000);
    load_imem(9'h02D, 32'h00000000);

    // compare
    // 0x02E: SLT r4,r5,r8,0
    load_imem(9'h02E, 32'hA4580000);
    // 0x02F~031: NOP x3
    load_imem(9'h02F, 32'h00000000);
    load_imem(9'h030, 32'h00000000);
    load_imem(9'h031, 32'h00000000);
    // 0x032: BNEZ r8,.L_inner_inc  imm=2
    load_imem(9'h032, 32'h98000002);

    // swap
    // 0x033: SW r9,r0,r5,0
    load_imem(9'h033, 32'h79050000);
    // 0x034: SW r10,r0,r4,0
    load_imem(9'h034, 32'h7A040000);

    // INNER_INC
    // 0x035: ADDI r3,r0,r3,1
    load_imem(9'h035, 32'h33030001);
    // 0x036~038: NOP x3
    load_imem(9'h036, 32'h00000000);
    load_imem(9'h037, 32'h00000000);
    load_imem(9'h038, 32'h00000000);
    // 0x039: BNEZ r1,.L_inner_check  imm=-45=0xFFD3
    load_imem(9'h039, 32'h9100FFD3);

    // OUTER_INC
    // 0x03A: ADDI r2,r0,r2,1
    load_imem(9'h03A, 32'h32020001);
    // 0x03B~03D: NOP x3
    load_imem(9'h03B, 32'h00000000);
    load_imem(9'h03C, 32'h00000000);
    load_imem(9'h03D, 32'h00000000);
    // 0x03E: BNEZ r1,.L_outer_check  imm=-59=0xFFC5
    load_imem(9'h03E, 32'h9100FFC5);

    // DONE
    // 0x03F: NOP
    load_imem(9'h03F, 32'h00000000);

    // =====================
    // Load data memory
    // array: 323, 123, -455, 2, 98, 125, 10, 65, -56, 0
    // SLL i*4 → addr 0,4,8,12... 所以存在 mem[0],mem[4],mem[8]...
    // =====================
    load_dmem(8'h00, 64'd323);
    load_dmem(8'h04, 64'd123);
    load_dmem(8'h08, 64'hFFFFFFFFFFFFFF39); // -455
    load_dmem(8'h0C, 64'd2);
    load_dmem(8'h10, 64'd98);
    load_dmem(8'h14, 64'd125);
    load_dmem(8'h18, 64'd10);
    load_dmem(8'h1C, 64'd65);
    load_dmem(8'h20, 64'hFFFFFFFFFFFFFFC8); // -56
    load_dmem(8'h24, 64'd0);

    // =====================
    // Release reset
    // =====================
    @(negedge clk);
    rst = 0;

    // =====================
    // Run simulation
    // =====================
    repeat(5000) @(posedge clk);

    // =====================
    // Check result
    // =====================
    pass_count = 0;
    fail_count = 0;

    $display("==============================");
    $display("  Bubble Sort Result Check");
    $display("==============================");
    $display("idx | expected | got      | result");
    $display("----+----------+----------+-------");

    for (i = 0; i < 10; i = i + 1) begin
        got = $signed(dut.u_mem.mem[i*4]);
        if (got === expected[i]) begin
            $display(" %0d  | %6d   | %6d   | PASS", i, expected[i], got);
            pass_count = pass_count + 1;
        end else begin
            $display(" %0d  | %6d   | %6d   | FAIL <<<", i, expected[i], got);
            fail_count = fail_count + 1;
        end
    end

    $display("==============================");
    $display("  PASS: %0d / 10", pass_count);
    if (fail_count == 0)
        $display("  ALL PASS! Bubble sort correct.");
    else
        $display("  FAIL: %0d error(s).", fail_count);
    $display("==============================");

    $finish;
end

// =====================
// Timeout watchdog
// =====================
initial begin
    #500000;
    $display("TIMEOUT: simulation did not finish.");
    $finish;
end

// =====================
// Waveform dump
// =====================
initial begin
    $dumpfile("tb_pipeline.vcd");
    $dumpvars(0, tb_pipeline);
end

endmodule
