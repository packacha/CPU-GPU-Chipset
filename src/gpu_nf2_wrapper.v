///////////////////////////////////////////////////////////////////////////////
// gpu_nf2_wrapper.v — GPU wrapper for NF2.1 user data path
//
// Replaces the "ids" module in the Lab4 data path chain:
//   input_arbiter → output_port_lookup → [GPU_WRAPPER] → output_queues
//
// 1. Data path:  fallthrough_small_fifo passthrough (packets flow untouched)
// 2. Register chain: manual decode within NF2.1 UDP register ring
// 3. GPU core: gpu_top instantiated with Port B mapped to register interface
//
// Register map (12-bit local offset within block):
//   0x000       GPU_CTRL   [W] bit[0]=gpu_reset (1=hold reset, 0=run)
//   0x001       GPU_STATUS [R] bit[0]=kernel_done
//   0x400-0x7FF IMEM[0..1023]  direct-mapped 32-bit words
//   0x800-0xFFF DMEM[0..1023]  two 32-bit halves per 64-bit word
//               even addr → lower 32 bits, odd addr → upper 32 bits
//               Write sequence: write lower first, then upper triggers 64-bit write
//
// Target: Virtex-II Pro XC2VP50, Verilog-2001, ISE 10.1
///////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
`include "gpu_params.vh"

module gpu_nf2_wrapper
   #(
      parameter DATA_WIDTH = 64,
      parameter CTRL_WIDTH = DATA_WIDTH/8,
      parameter UDP_REG_SRC_WIDTH = 2
   )
   (
      // --- Data path interface ---
      input  [DATA_WIDTH-1:0]             in_data,
      input  [CTRL_WIDTH-1:0]             in_ctrl,
      input                               in_wr,
      output                              in_rdy,

      output [DATA_WIDTH-1:0]             out_data,
      output [CTRL_WIDTH-1:0]             out_ctrl,
      output                              out_wr,
      input                               out_rdy,

      // --- Register interface (NF2.1 ring) ---
      input                               reg_req_in,
      input                               reg_ack_in,
      input                               reg_rd_wr_L_in,
      input  [`UDP_REG_ADDR_WIDTH-1:0]    reg_addr_in,
      input  [`CPCI_NF2_DATA_WIDTH-1:0]   reg_data_in,
      input  [UDP_REG_SRC_WIDTH-1:0]      reg_src_in,

      output reg                              reg_req_out,
      output reg                              reg_ack_out,
      output reg                              reg_rd_wr_L_out,
      output reg [`UDP_REG_ADDR_WIDTH-1:0]    reg_addr_out,
      output reg [`CPCI_NF2_DATA_WIDTH-1:0]   reg_data_out,
      output reg [UDP_REG_SRC_WIDTH-1:0]      reg_src_out,

      // --- Misc ---
      input                                reset,
      input                                clk
   );

   // ================================================================
   // GPU Block Address in NF2.1 UDP Register Space
   // ================================================================
   // GPU_BLOCK_ADDR and GPU_REG_ADDR_WIDTH are auto-generated in
   // registers.v by nf_register_gen.pl from gpu.xml + project.xml.
   //
   // Register sub-regions within our local address space:
   //   0x000-0x00F  Control/status (GPU_CTRL, GPU_STATUS from registers.v)
   //   0x400-0x7FF  IMEM direct-mapped (1024 x 32-bit)
   //   0x800-0xFFF  DMEM direct-mapped (1024 x 64-bit via 2x32-bit halves)

   // Register sub-regions (local offsets, always valid for REG_ADDR_WIDTH >= 12)
   localparam IMEM_BASE         = 12'h400;   // 0x400-0x7FF
   localparam DMEM_BASE         = 12'h800;   // 0x800-0xFFF

   // Region identification for saved reads
   localparam RGN_CTRL = 2'd0;
   localparam RGN_IMEM = 2'd1;
   localparam RGN_DMEM = 2'd2;

   // ================================================================
   // 1. DATA PATH — Simple FIFO passthrough
   //    Packets flow through unchanged; GPU sits off to the side.
   // ================================================================

   wire [DATA_WIDTH-1:0]  fifo_out_data;
   wire [CTRL_WIDTH-1:0]  fifo_out_ctrl;
   wire                   fifo_nearly_full;
   wire                   fifo_empty;

   fallthrough_small_fifo #(
      .WIDTH(CTRL_WIDTH + DATA_WIDTH),
      .MAX_DEPTH_BITS(2)
   ) passthrough_fifo (
      .din           ({in_ctrl, in_data}),
      .wr_en         (in_wr),
      .rd_en         (!fifo_empty && out_rdy),
      .dout          ({fifo_out_ctrl, fifo_out_data}),
      .full          (),
      .nearly_full   (fifo_nearly_full),
      .empty         (fifo_empty),
      .reset         (reset),
      .clk           (clk)
   );

   assign in_rdy   = !fifo_nearly_full;
   assign out_data  = fifo_out_data;
   assign out_ctrl  = fifo_out_ctrl;
   assign out_wr    = !fifo_empty;

   // ================================================================
   // 2. ADDRESS DECODE (combinational)
   // ================================================================

   wire block_match = (reg_addr_in[`UDP_REG_ADDR_WIDTH-1 : `GPU_REG_ADDR_WIDTH]
                        == `GPU_BLOCK_ADDR);

   wire [`GPU_REG_ADDR_WIDTH-1:0] local_addr = reg_addr_in[`GPU_REG_ADDR_WIDTH-1:0];

   wire ctrl_region = block_match && (local_addr < IMEM_BASE);
   wire imem_region = block_match && (local_addr >= IMEM_BASE)
                                  && (local_addr <  DMEM_BASE);
   wire dmem_region = block_match && (local_addr >= DMEM_BASE);

   wire [`IMEM_ADDR_W-1:0] imem_reg_addr = local_addr[`IMEM_ADDR_W-1:0];
   wire [`DMEM_ADDR_W-1:0] dmem_reg_addr = local_addr[`DMEM_ADDR_W:1];
   wire                     dmem_half_sel = local_addr[0]; // 0=lo, 1=hi

   // ================================================================
   // 3. GPU CONTROL REGISTERS
   // ================================================================

   reg  gpu_ctrl_reset;   // bit[0] of GPU_CTRL — software-controlled reset
   wire gpu_kernel_done;  // from gpu_top

   // Control register write
   always @(posedge clk) begin
      if (reset) begin
         gpu_ctrl_reset <= 1'b1;  // GPU starts in reset
      end else if (reg_req_in && !reg_ack_in && !reg_rd_wr_L_in
                   && ctrl_region && (local_addr[3:0] == `GPU_CTRL)) begin
         gpu_ctrl_reset <= reg_data_in[0];
      end
   end

   // GPU reset = system reset OR software-controlled reset
   wire gpu_rst = reset | gpu_ctrl_reset;

   // Status readback
   wire [31:0] gpu_status = {31'd0, gpu_kernel_done};

   // ================================================================
   // 4. DMEM HOLDING REGISTER (64-bit write via 32-bit bus)
   // ================================================================
   //
   // Write sequence for DMEM word N:
   //   1. Write lower 32 bits to DMEM_BASE + 2*N + 0 → holding register
   //   2. Write upper 32 bits to DMEM_BASE + 2*N + 1 → triggers 64-bit write

   reg [31:0] dmem_holding_reg;

   always @(posedge clk) begin
      if (reset) begin
         dmem_holding_reg <= 32'd0;
      end else if (reg_req_in && !reg_ack_in && !reg_rd_wr_L_in
                   && dmem_region && !dmem_half_sel) begin
         dmem_holding_reg <= reg_data_in;
      end
   end

   // ================================================================
   // 5. PORT B SIGNALS TO GPU
   // ================================================================

   // IMEM Port B
   wire [`IMEM_ADDR_W-1:0] ext_imem_addr;
   wire                     ext_imem_wr_en;
   wire [`INSTR_WIDTH-1:0]  ext_imem_wr_data;
   wire [`INSTR_WIDTH-1:0]  ext_imem_rd_data;

   // DMEM Port B
   wire [`DMEM_ADDR_W-1:0]  ext_dmem_addr;
   wire                      ext_dmem_wr_en;
   wire [63:0]               ext_dmem_wr_data;
   wire [63:0]               ext_dmem_rd_data;

   // Address drives (active in both read and write cycles)
   assign ext_imem_addr    = imem_reg_addr;
   assign ext_dmem_addr    = dmem_reg_addr;

   // Write data
   assign ext_imem_wr_data = reg_data_in;
   assign ext_dmem_wr_data = {reg_data_in, dmem_holding_reg};

   // Write enables — only during active non-read requests (not during read_pending)
   reg read_pending;  // forward declaration for use in combinational logic

   assign ext_imem_wr_en = !read_pending && reg_req_in && !reg_ack_in
                           && imem_region && !reg_rd_wr_L_in;

   assign ext_dmem_wr_en = !read_pending && reg_req_in && !reg_ack_in
                           && dmem_region && !reg_rd_wr_L_in && dmem_half_sel;

   // ================================================================
   // 6. REGISTER CHAIN STATE MACHINE
   // ================================================================
   //
   // Writes:  1-cycle (handle immediately, set ack)
   // Reads:   2-cycle (cycle N: set BRAM addr; cycle N+1: output BRAM data)
   //
   // The NF2.1 ring sends one request at a time (udp_reg_master waits
   // for round-trip), so overlapping requests cannot occur.

   // read_pending already declared above
   reg                              saved_rd_wr_L;
   reg [`UDP_REG_ADDR_WIDTH-1:0]   saved_addr;
   reg [UDP_REG_SRC_WIDTH-1:0]     saved_src;
   reg [1:0]                        saved_region;
   reg                              saved_dmem_half;

   always @(posedge clk) begin
      if (reset) begin
         reg_req_out     <= 1'b0;
         reg_ack_out     <= 1'b0;
         reg_rd_wr_L_out <= 1'b0;
         reg_addr_out    <= {`UDP_REG_ADDR_WIDTH{1'b0}};
         reg_data_out    <= {`CPCI_NF2_DATA_WIDTH{1'b0}};
         reg_src_out     <= {UDP_REG_SRC_WIDTH{1'b0}};
         read_pending    <= 1'b0;
         saved_rd_wr_L   <= 1'b0;
         saved_addr      <= {`UDP_REG_ADDR_WIDTH{1'b0}};
         saved_src       <= {UDP_REG_SRC_WIDTH{1'b0}};
         saved_region    <= 2'd0;
         saved_dmem_half <= 1'b0;
      end
      else if (read_pending) begin
         // --- Cycle N+1: BRAM data now ready, output with ack ---
         read_pending    <= 1'b0;
         reg_req_out     <= 1'b1;
         reg_ack_out     <= 1'b1;
         reg_rd_wr_L_out <= saved_rd_wr_L;
         reg_addr_out    <= saved_addr;
         reg_src_out     <= saved_src;

         case (saved_region)
            RGN_CTRL: reg_data_out <= gpu_status;
            RGN_IMEM: reg_data_out <= ext_imem_rd_data;
            RGN_DMEM: reg_data_out <= saved_dmem_half
                                      ? ext_dmem_rd_data[63:32]
                                      : ext_dmem_rd_data[31:0];
            default:  reg_data_out <= 32'd0;
         endcase
      end
      else begin
         // --- Default: register and pass through ---
         reg_req_out     <= reg_req_in;
         reg_ack_out     <= reg_ack_in;
         reg_rd_wr_L_out <= reg_rd_wr_L_in;
         reg_addr_out    <= reg_addr_in;
         reg_data_out    <= reg_data_in;
         reg_src_out     <= reg_src_in;

         if (reg_req_in && !reg_ack_in && block_match) begin
            if (!reg_rd_wr_L_in) begin
               // === WRITE: handle immediately (1 cycle) ===
               reg_ack_out <= 1'b1;
               // Side-effects (IMEM/DMEM writes, ctrl latch) handled
               // by combinational assigns and always blocks above.
            end
            else begin
               // === READ: need 1 extra cycle for BRAM latency ===
               read_pending    <= 1'b1;
               reg_req_out     <= 1'b0;  // Suppress pass-through this cycle
               reg_ack_out     <= 1'b0;

               // Save context for next cycle
               saved_rd_wr_L   <= reg_rd_wr_L_in;
               saved_addr      <= reg_addr_in;
               saved_src       <= reg_src_in;
               saved_dmem_half <= dmem_half_sel;

               if (ctrl_region)
                  saved_region <= RGN_CTRL;
               else if (imem_region)
                  saved_region <= RGN_IMEM;
               else
                  saved_region <= RGN_DMEM;
            end
         end
      end
   end

   // ================================================================
   // 7. GPU CORE INSTANTIATION
   // ================================================================

   gpu_top u_gpu (
      .clk              (clk),
      .rst              (gpu_rst),

      // Single-thread mode: thread 0, block 0, block_dim 1
      .thread_id        (32'd0),
      .block_id         (32'd0),
      .block_dim        (32'd1),

      .kernel_done      (gpu_kernel_done),

      // IMEM Port B — register interface
      .ext_imem_addr    (ext_imem_addr),
      .ext_imem_wr_en   (ext_imem_wr_en),
      .ext_imem_wr_data (ext_imem_wr_data),
      .ext_imem_rd_data (ext_imem_rd_data),

      // DMEM Port B — register interface
      .ext_dmem_addr    (ext_dmem_addr),
      .ext_dmem_wr_en   (ext_dmem_wr_en),
      .ext_dmem_wr_data (ext_dmem_wr_data),
      .ext_dmem_rd_data (ext_dmem_rd_data)
   );

endmodule
