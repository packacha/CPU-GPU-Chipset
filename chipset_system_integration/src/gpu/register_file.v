//============================================================================
// register_file.v — 16×64-bit FF-based register file
// 3 async read ports, 1 sync write port
// R0 = hardwired zero, R13/R14/R15 = thread_id/block_id/block_dim
// Target: Verilog-2001 only (ISE 10.1)
//============================================================================
`timescale 1ns / 1ps
`include "gpu_params.vh"

module register_file (
    input                       clk,
    input                       rst,

    // Thread identity (externally driven into R13/R14/R15)
    input  [31:0]               thread_id,
    input  [31:0]               block_id,
    input  [31:0]               block_dim,

    // Write port (from writeback stage)
    input                       wr_en,
    input  [`REG_ADDR_W-1:0]    wr_addr,
    input  [`DATA_WIDTH-1:0]    wr_data,

    // Read port 1 (rs1)
    input  [`REG_ADDR_W-1:0]    rd_addr1,
    output [`DATA_WIDTH-1:0]    rd_data1,

    // Read port 2 (rs2)
    input  [`REG_ADDR_W-1:0]    rd_addr2,
    output [`DATA_WIDTH-1:0]    rd_data2,

    // Read port 3 (rs3 — for FMA)
    input  [`REG_ADDR_W-1:0]    rd_addr3,
    output [`DATA_WIDTH-1:0]    rd_data3
);

    //------------------------------------------------------------------------
    // Register storage (FF-based, NOT BRAM)
    //------------------------------------------------------------------------
    reg [`DATA_WIDTH-1:0] regs [0:`REG_COUNT-1];

    integer k;

    //------------------------------------------------------------------------
    // Synchronous write with reset
    //------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            for (k = 0; k < `REG_COUNT; k = k + 1)
                regs[k] <= {`DATA_WIDTH{1'b0}};
        end else if (wr_en && wr_addr != `REG_ZERO
                            && wr_addr != `REG_THREADID
                            && wr_addr != `REG_BLOCKID
                            && wr_addr != `REG_BLOCKDIM) begin
            regs[wr_addr] <= wr_data;
        end
    end

    //------------------------------------------------------------------------
    // Async read with special register overrides
    // Uses continuous assign — XST 10.1 cannot handle always @(*) with
    // array element reads (regs[addr]) in sensitivity list inference.
    //------------------------------------------------------------------------
    assign rd_data1 = (rd_addr1 == `REG_ZERO)     ? {`DATA_WIDTH{1'b0}} :
                      (rd_addr1 == `REG_THREADID)  ? {{32{1'b0}}, thread_id} :
                      (rd_addr1 == `REG_BLOCKID)   ? {{32{1'b0}}, block_id} :
                      (rd_addr1 == `REG_BLOCKDIM)  ? {{32{1'b0}}, block_dim} :
                      regs[rd_addr1];

    assign rd_data2 = (rd_addr2 == `REG_ZERO)     ? {`DATA_WIDTH{1'b0}} :
                      (rd_addr2 == `REG_THREADID)  ? {{32{1'b0}}, thread_id} :
                      (rd_addr2 == `REG_BLOCKID)   ? {{32{1'b0}}, block_id} :
                      (rd_addr2 == `REG_BLOCKDIM)  ? {{32{1'b0}}, block_dim} :
                      regs[rd_addr2];

    assign rd_data3 = (rd_addr3 == `REG_ZERO)     ? {`DATA_WIDTH{1'b0}} :
                      (rd_addr3 == `REG_THREADID)  ? {{32{1'b0}}, thread_id} :
                      (rd_addr3 == `REG_BLOCKID)   ? {{32{1'b0}}, block_id} :
                      (rd_addr3 == `REG_BLOCKDIM)  ? {{32{1'b0}}, block_dim} :
                      regs[rd_addr3];

endmodule
