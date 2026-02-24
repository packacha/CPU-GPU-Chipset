`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: inst_mem ? True Dual-Port Block RAM
//
// Xilinx Spartan-3A BRAM inference template.
// 32-bit width × 512 depth (matches team protocol).
//
// Port A ? CPU datapath (read-only during execution)
//   addra:  word address from PC[10:2]
//   douta:  fetched instruction (registered output, 1-cycle latency)
//   wea:    write enable (tied low during execution; available for self-modifying code)
//   dina:   write data (unused during execution)
//
// Port B ? PCI register interface (read/write)
//   addrb:  word address from PCI
//   doutb:  read-back data (for PCI verification after programming)
//   web:    write enable (high during program loading)
//   dinb:   write data (instruction to store)
//////////////////////////////////////////////////////////////////////////////////
module inst_mem(
    input         clk,

    // Port A ? CPU datapath
    input  [8:0]  addra,
    input  [31:0] dina,
    input         wea,
    output reg [31:0] douta,

    // Port B ? PCI register interface
    input  [8:0]  addrb,
    input  [31:0] dinb,
    input         web,
    output reg [31:0] doutb
);

    // 32-bit × 512 memory array
    reg [31:0] mem [0:511];

    // Port A: registered read, optional write
    always @(posedge clk) begin
        if (wea)
            mem[addra] <= dina;
        douta <= mem[addra];
    end

    // Port B: registered read, optional write
    always @(posedge clk) begin
        if (web)
            mem[addrb] <= dinb;
        doutb <= mem[addrb];
    end

endmodule
