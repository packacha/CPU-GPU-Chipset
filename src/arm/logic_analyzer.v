`timescale 1ns / 1ps

// Behavioral Logic Analyzer trace buffer
// Replaces Xilinx CoreGen IP core with portable behavioral BRAM.
// Port A: write-only (trace capture)
// Port B: read-only (PCI readback)
// 2048 x 64-bit true dual-port BRAM

module logic_analyzer(
    input         clk,
    // Port A: write (trace capture)
    input  [10:0] addra,
    input  [63:0] dina,
    input         wea,
    // Port B: read (PCI readback)
    input  [10:0] addrb,
    output reg [63:0] doutb
);

    reg [63:0] mem [0:2047];

    // Port A: write-only
    always @(posedge clk) begin
        if (wea)
            mem[addra] <= dina;
    end

    // Port B: read-only (synchronous)
    always @(posedge clk) begin
        doutb <= mem[addrb];
    end

endmodule
