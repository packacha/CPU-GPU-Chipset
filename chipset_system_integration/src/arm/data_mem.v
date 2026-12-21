`timescale 1ns / 1ps

// Module: data_mem , MEM Stage , Quad-Thread
//

// Added 2-bit thread_id pass-through in the internal MEM/WB register.
// Data memory is shared across all threads (all threads can access any address).
//

module data_mem(
    input         clk,

    // Port A , CPU datapath
    input  [63:0] addr,
    input  [63:0] dina,
    input         WMemEn,
    output reg [63:0] douta,
    output reg [63:0] skip_mem,

    // MEM/WB pipeline register , control signals
    input         i_WRegEn,
    input  [3:0]  i_WReg1,
    input         i_ctrl_mem2reg,
    output reg    o_MRegEn,
    output reg [3:0] o_WReg1,
    output reg    o_ctrl_mem2reg,

    // Thread ID pass-through
    input  [1:0]  i_thread_id,
    output reg [1:0] o_thread_id,

    // PC index pass-through (for logic analyzer trace)
    input  [4:0]  i_pc_idx,
    output reg [4:0] o_pc_idx,

    // Port B , PCI register interface
    input         web,
    input  [63:0] dinb,
    input  [7:0]  addrb,
    output reg [63:0] doutb,

    // External memory port (FIFO BRAM access via MEM stage)
    // Active when CPU addr[7]=1: maps CPU addr 128-255 to ext addr 0-127
    output [7:0]  ext_mem_addr,
    output [63:0] ext_mem_din,
    output        ext_mem_we,
    input  [63:0] ext_mem_dout
);

    // Word address from ALU result
    wire [7:0] addra = addr[7:0];

    // Address decode: bit[7] selects external FIFO BRAM vs internal DMEM
    wire addr_is_ext = addra[7];

    // External port signals (active when addr[7]=1)
    assign ext_mem_addr = {1'b0, addra[6:0]};  // CPU 128-255 -> FIFO BRAM 0-127
    assign ext_mem_din  = dina;
    assign ext_mem_we   = WMemEn & addr_is_ext;

    // Track whether previous cycle was external (for registered output mux)
    reg was_ext;
    always @(posedge clk) was_ext <= addr_is_ext;

    // 64-bit , 256 memory array (shared across all threads)
    // CPU uses 0-127 directly; 128-255 exist but only PCI Port B accesses them
    reg [63:0] mem [0:255];

    // Internal DMEM read (always performed, muxed at output)
    reg [63:0] dmem_rd;

    // Port A: CPU datapath (read/write)
    // Only write internal DMEM when addr[7]=0
    always @(posedge clk) begin
        if (WMemEn && !addr_is_ext)
            mem[addra] <= dina;
        dmem_rd <= mem[addra];
    end

    // Output mux: select between internal DMEM and external FIFO BRAM
    always @(*) douta = was_ext ? ext_mem_dout : dmem_rd;

    // Port B: PCI register interface (always accesses internal DMEM)
    always @(posedge clk) begin
        if (web)
            mem[addrb] <= dinb;
        doutb <= mem[addrb];
    end

    // ALU result pass-through (registered, matches douta latency)
    always @(posedge clk) begin
        skip_mem <= addr;
    end

    // MEM/WB pipeline register , control signals + thread_id
    always @(posedge clk) begin
        o_WReg1        <= i_WReg1;
        o_MRegEn       <= i_WRegEn;
        o_ctrl_mem2reg <= i_ctrl_mem2reg;
        o_thread_id    <= i_thread_id;
        o_pc_idx       <= i_pc_idx;
    end

endmodule
