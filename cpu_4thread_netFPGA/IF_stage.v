`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: IF_stage (Instruction Fetch) ? Quad-Thread Fine-Grained Multithreading
//
// REAL RTL FIX:
//   Keep each thread's PC confined to its own 0x200-byte IMEM region.
//   Region base = {thread_id, 9'b0} -> 0x000/0x200/0x400/0x600
//   PC advances by +4 within the low 9 bits only (wraps inside the region).
//
// Why needed:
//   Without this, T1/T2/T3 will eventually run off the end of IMEM and wrap to 0,
//   then execute Thread0 bubble-sort code and corrupt shared DMEM.
//
//////////////////////////////////////////////////////////////////////////////////
module IF_stage(
    input         clk,
    input         rst,
	 input			start_stop,

    // Port B ? PCI register interface
    input         intf_wen_imem,
    input  [8:0]  intf_addr_imem,
    input  [31:0] intf_data_imem,
    output [31:0] intf_dout_imem,

    // CPU datapath output (aligned with BRAM output, 1 cycle after fetch)
    output [31:0] data_out,          // fetched instruction
    output reg [10:0] pc_plus4_out,  // instruction_address + 4
    output reg [1:0]  thread_id_out, // thread that owns data_out

    // Thread control
    input  [1:0]  thread_id,         // current cycle's thread (from global counter)

    // Branch control (from ID stage, targets a specific thread)
    input         ctrl_branch,
    input  [63:0] branch_addr,
    input  [1:0]  branch_thread_id
);

    // ================================================================
    // Per-thread PC registers (4 x 11-bit)
    //   Format: {thread_id[1:0], offset[8:0]}  (offset is byte address within 0x200 region)
    // ================================================================
    reg [10:0] pc [0:3];

    // Current PC and offset for the fetching thread
    wire [10:0] current_pc   = pc[thread_id];
    wire [8:0]  current_off  = current_pc[8:0];
    wire [8:0]  next_off     = current_off + 9'd4;          // wraps inside region
    wire [10:0] next_pc_seq  = {thread_id, next_off};       // force region base

    // Branch target confined to branch_thread_id region
    // (use low 9 bits of branch_addr as offset)
    wire [10:0] next_pc_br   = {branch_thread_id, branch_addr[8:0]};

    // ================================================================
    // PC update + delayed outputs
    // ================================================================
    always @(posedge clk) begin
        if (rst) begin
            pc[0] <= 11'h000;   // 0x000
            pc[1] <= 11'h200;   // 0x200
            pc[2] <= 11'h400;   // 0x400
            pc[3] <= 11'h600;   // 0x600
            pc_plus4_out  <= 11'd0;
            thread_id_out <= 2'd0;
        end else if (start_stop) begin
            // Advance fetching thread PC inside its region
            pc[thread_id] <= next_pc_seq;

            // Branch override (also confined inside that thread's region)
            if (ctrl_branch)
                pc[branch_thread_id] <= next_pc_br;

            // Capture delayed outputs (keep consistent with sequential next PC)
            pc_plus4_out  <= next_pc_seq;
            thread_id_out <= thread_id;
        end
    end

    // ================================================================
    // Instruction Memory ? True Dual-Port BRAM
    // ================================================================
//    inst_mem m_imem (
//        .clk   (clk),
//        .addra (current_pc[10:2]),     // word index inside the 512-word IMEM
//        .dina  (32'd0),
//        .wea   (1'b0),
//        .douta (data_out),
//        .addrb (intf_addr_imem),
//        .dinb  (intf_data_imem),
//        .web   (intf_wen_imem),
//        .doutb (intf_dout_imem)
//    );
	 
	 imem_core imem(
				.addra(current_pc[10:2]),
				.addrb(intf_addr_imem),
				.clka(clk),
				.clkb(clk),
				.dina(32'd0),
				.dinb(intf_data_imem),
				.douta(data_out),
				.doutb(intf_dout_imem),
				.wea(1'b0),
				.web(intf_wen_imem));

endmodule