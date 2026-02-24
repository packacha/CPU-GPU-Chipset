`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: data_mem ? MEM Stage ? Quad-Thread
//
// Changes: Added 2-bit thread_id pass-through in the internal MEM/WB register.
// Data memory is shared across all threads (all threads can access any address).
//////////////////////////////////////////////////////////////////////////////////
module data_mem(
    input         clk,

    // Port A ? CPU datapath
    input  [63:0] addr,
    input  [63:0] dina,
    input         WMemEn,
    output reg [63:0] douta,
    output reg [63:0] skip_mem,

    // MEM/WB pipeline register ? control signals
    input         i_WRegEn,
    input  [3:0]  i_WReg1,
    input         i_ctrl_mem2reg,
    output reg    o_MRegEn,
    output reg [3:0] o_WReg1,
    output reg    o_ctrl_mem2reg,

    // Thread ID pass-through
    input  [1:0]  i_thread_id,
    output reg [1:0] o_thread_id,

    // Port B ? PCI register interface
    input         web,
    input  [63:0] dinb,
    input  [7:0]  addrb,
    output reg [63:0] doutb
);

//    // Word address from ALU result
//    wire [7:0] addra = addr[7:0];
//
//    // 64-bit × 256 memory array (shared across all threads)
//    reg [63:0] mem [0:255];
//
//    // Port A: CPU datapath (read/write)
//    always @(posedge clk) begin
//        if (WMemEn)
//            mem[addra] <= dina;
//        douta <= mem[addra];
//    end
//
//    // Port B: PCI register interface (read/write)
//    always @(posedge clk) begin
//        if (web)
//            mem[addrb] <= dinb;
//        doutb <= mem[addrb];
//    end
	 
	 dmem_core dmem(
					.addra(addr[7:0]),
					.addrb(addrb),
					.clka(clk),
					.clkb(clk),
					.dina(dina),
					.dinb(dinb),
					.douta(douta),
					.doutb(doutb),
					.wea(WMemEn),
					.web(web));

    // ALU result pass-through (registered, matches douta latency)
    always @(posedge clk) begin
        skip_mem <= addr;
    end

    // MEM/WB pipeline register ? control signals + thread_id
    always @(posedge clk) begin
        o_WReg1        <= i_WReg1;
        o_MRegEn       <= i_WRegEn;
        o_ctrl_mem2reg <= i_ctrl_mem2reg;
        o_thread_id    <= i_thread_id;
    end

endmodule
