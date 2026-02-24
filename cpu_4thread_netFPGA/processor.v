`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: processor (Top-level 5-stage ARM pipeline) ? Quad-Thread FGMT
//
// Fine-Grained Multithreading (FGMT) with 4 hardware threads.
//
// Key design changes from single-thread:
//   1. Global 2-bit round-robin thread_id counter (0?1?2?3?0?...)
//   2. IF_stage has 4 independent PCs, muxed by thread_id
//   3. ID has 64-entry register file (4 threads × 16 regs)
//   4. Per-thread CPSR flags (4 sets of N,Z,C,V)
//   5. thread_id travels through all pipeline registers
//   6. Branch flush eliminated: round-robin guarantees 4-cycle spacing
//      between same-thread instructions, so the branch target PC is
//      always ready before the next fetch of the same thread.
//
// Memory architecture (unchanged, shared across threads):
//   IMEM: True Dual-Port BRAM, 32-bit × 512
//   DMEM: True Dual-Port BRAM, 64-bit × 256
//
// Hierarchy:
//   processor
//   +-- IF_stage            (IF: 4×PC + IMEM)
//   |   +-- inst_mem
//   +-- ifid_reg            (IF/ID + thread_id)
//   +-- ID                  (ID: decode + 64-entry register file)
//   +-- idex_reg            (ID/EX + thread_id)
//   +-- EX_stage            (EX: barrel shifter + ALU)
//   |   +-- alu64
//   +-- exmem_reg           (EX/MEM + thread_id)
//   +-- data_mem            (MEM: DMEM + MEM/WB reg + thread_id)
//   +-- WB                  (WB: writeback mux + thread_id)
//   +-- Per-thread CPSR registers (4 × {N,Z,C,V})
//////////////////////////////////////////////////////////////////////////////////
module processor #(
      parameter DATA_WIDTH = 64,
      parameter CTRL_WIDTH = DATA_WIDTH/8,
      parameter UDP_REG_SRC_WIDTH = 2
   )
	 (
	 //passthrough
      input  [DATA_WIDTH-1:0]             in_data,
      input  [CTRL_WIDTH-1:0]             in_ctrl,
      input                               in_wr,
      output                              in_rdy,

      output [DATA_WIDTH-1:0]             out_data,
      output [CTRL_WIDTH-1:0]             out_ctrl,
      output                              out_wr,
      input                               out_rdy,
      
      // --- Register interface
      input                               reg_req_in, //valid transaction to either read or write. Passthrough
      input                               reg_ack_in, //if == 1 -> previous module handled request, so pass it on. If handeling, then mark it =1.
      input                               reg_rd_wr_L_in, //0->write, 1->read
      input  [`UDP_REG_ADDR_WIDTH-1:0]    reg_addr_in, //address of the MODULE, NOT the index in memory. [BLOCKTAG:OFFSET]
      input  [`CPCI_NF2_DATA_WIDTH-1:0]   reg_data_in, //data needed to store 
      input  [UDP_REG_SRC_WIDTH-1:0]      reg_src_in, //origin of request. normally just Passthrough

      output                              reg_req_out,
      output                              reg_ack_out,
      output                              reg_rd_wr_L_out,
      output  [`UDP_REG_ADDR_WIDTH-1:0]   reg_addr_out,
      output  [`CPCI_NF2_DATA_WIDTH-1:0]  reg_data_out,
      output  [UDP_REG_SRC_WIDTH-1:0]     reg_src_out,

      // misc
      input                                reset,
      input                                clk
   );

	 //Handle passthrough
	 assign out_data = in_data;
	 assign out_ctrl = in_ctrl;
	 assign out_wr = in_wr;
	 assign in_rdy = out_rdy;
	 
	 assign reg_req_out     = reg_req_in;
	 assign reg_rd_wr_L_out = reg_rd_wr_L_in;
	 assign reg_addr_out    = reg_addr_in;
	 assign reg_src_out     = reg_src_in;
	 
	 
	 // Parameters of command addresses from ring
	localparam CPU_BLOCK_W = 19;
	localparam CPU_REG_W   = `UDP_REG_ADDR_WIDTH - CPU_BLOCK_W; // = 4 
	localparam [CPU_BLOCK_W-1:0] CPU_BLOCK_ADDR = 19'h0000c;
	

	wire [CPU_BLOCK_W-1:0] blk = reg_addr_in[`UDP_REG_ADDR_WIDTH-1:CPU_REG_W]; // [22:4] 27 bits to 23 bits. 19 bits to confirm CPU address match
	wire [CPU_REG_W-1:0]   regw = reg_addr_in[CPU_REG_W-1:0];                  // [3:0] last 4 bits for registers to command type

	wire cpu_hit = (blk == CPU_BLOCK_ADDR);
		
	  // Software regs (write by PCI)
	  wire hit_cpu_ctr = cpu_hit && (regw == 4'd0);
	  wire hit_la_addr = cpu_hit && (regw == 4'd1);
	  wire hit_la_ctrl = cpu_hit && (regw == 4'd2);
	  wire hit_imem_addr = cpu_hit && (regw == 4'd3);
	  wire hit_imem_data = cpu_hit && (regw == 4'd4);
	  wire hit_imem_cmd = cpu_hit && (regw == 4'd5);
	  wire hit_dmem_addr = cpu_hit && (regw == 4'd6);
	  wire hit_dmem_data_lo = cpu_hit && (regw == 4'd7);
	  wire hit_dmem_data_hi = cpu_hit && (regw == 4'd8);
	  wire hit_dmem_cmd = cpu_hit && (regw == 4'd9);
	  // Hardware regs (read by PCI)
	  wire hit_cpu_status = cpu_hit && (regw == 4'd10);
	  wire hit_imem_read = cpu_hit && (regw == 4'd11);
	  wire hit_dmem_read_lo = cpu_hit && (regw == 4'd12);
	  wire hit_dmem_read_hi = cpu_hit && (regw == 4'd13);
	  wire hit_la_read_lo = cpu_hit && (regw == 4'd14);
	  wire hit_la_read_hi = cpu_hit && (regw == 4'd15);

	
		// CPU START SIGNALS
	wire wr_valid = reg_req_in && !reg_ack_in && !reg_rd_wr_L_in;
	reg start_stop_signal; //still need to implement, too complicated to do now
	reg reset_pulse;
	always @(posedge clk) begin
		reset_pulse <= 0;
		if (wr_valid && hit_cpu_ctr) begin
			case (reg_data_in[2:0])
				3'd0: start_stop_signal <= 0; //stop
				3'd1: start_stop_signal <= 1; //start
				3'd2: reset_pulse <= 1;
			default: ; //need to make more control functions
			endcase
		end
	end
	
	
	wire reset_signal = reset_pulse | reset; //MAKE SURE TO UPDATE MODULES WITH THIS




//////////////////////////
// Global Thread Counter
//  Cycles: 0 ? 1 ? 2 ? 3 ? 0 ? ...
//////////////////////////

reg [1:0] thread_id;

always @(posedge clk) begin
    if (reset_signal)
        thread_id <= 2'd0;
    else if (start_stop_signal) begin //gates it to pause thread switching
        thread_id <= thread_id + 2'd1;
	 end
end

assign dbg_thread_id = thread_id;

//////////////////////////
// IF stage
//////////////////////////
	 localparam IMEM_AW = 9;         // 512 deep
	 localparam IMEM_DW = 32;
	
    wire [31:0] if_inst;
    wire [10:0] if_pc_raw;
	 

	wire imem_hit = hit_imem_addr || hit_imem_data || hit_imem_cmd;
		
	reg [IMEM_AW-1:0] imem_addr_reg;
	reg [IMEM_DW-1:0] imem_data_reg;
	reg 	 imem_we_pulse;

	
	always @(posedge clk) begin
		if (reset_signal) begin
			imem_addr_reg <= {IMEM_AW{1'b0}};
			imem_data_reg <= {IMEM_DW{1'b0}};
			imem_we_pulse <= 1'b0;
		end else begin
			imem_we_pulse <= 1'b0;
			if (imem_hit && wr_valid) begin
				if (hit_imem_addr) imem_addr_reg <= reg_data_in[IMEM_AW-1:0];
				if (hit_imem_data) imem_data_reg <= reg_data_in[31:0]; // low 32 bits
				if (hit_imem_cmd && reg_data_in[0]) imem_we_pulse <= 1'b1;  // trigger write once
			end
		end
	end

wire [10:0] if_pc_plus4;
wire [1:0]  if_thread_id_out;
wire [63:0] branch_addr;
wire        ctrl_branch;
wire [1:0]  id_thread_id;   // thread_id from IF/ID register (the branching thread)

reg        ctrl_branch_r;
reg [63:0] branch_addr_r;
reg [1:0]  branch_tid_r;

always @(posedge clk) begin
  if (reset_signal) begin
    ctrl_branch_r <= 1'b0;
    branch_addr_r <= 64'd0;
    branch_tid_r  <= 2'd0;
  end else if (start_stop_signal) begin
    ctrl_branch_r <= ctrl_branch;
    branch_addr_r <= branch_addr;
    branch_tid_r  <= id_thread_id;
  end
end


IF_stage u_if(
    .clk(clk),
    .rst(reset_signal),
	 .start_stop(start_stop_signal),
    // Port B ? PCI
    .intf_wen_imem(imem_we_pulse),
    .intf_addr_imem(imem_addr_reg),
    .intf_data_imem(imem_data_reg),
    .intf_dout_imem(intf_dout_imem), //debug signal
    // CPU datapath (aligned with BRAM output)
    .data_out(if_inst), 
    .pc_plus4_out(if_pc_plus4),
    .thread_id_out(if_thread_id_out),
    // Thread control
    .thread_id(thread_id),
    // Branch control (from ID stage)
    .ctrl_branch(ctrl_branch_r),
    .branch_addr(branch_addr_r),
    .branch_thread_id(branch_tid_r)
);

//////////////////////////
// IF/ID pipeline register
//////////////////////////

// In FGMT, branch flush is not needed because same-thread instructions
// are always 4 cycles apart. The flush input is tied low.
wire flush = 1'b0;

// IF_stage now internally delays thread_id and PC+4 to align with
// the BRAM registered output. No external delay registers needed.

wire [31:0] ifid_inst;
wire [10:0] ifid_pc;
wire [1:0]  ifid_thread_id;

ifid_reg u_ifid(
    .clk(clk),
    .rst(reset_signal),
    .flush(flush),
	 .start_stop(start_stop_signal),
    .i_inst(if_inst),
    .o_inst(ifid_inst),
    .i_pc(if_pc_plus4),
    .o_pc(ifid_pc),
    .i_thread_id(if_thread_id_out),
    .o_thread_id(ifid_thread_id)
);

//////////////////////////
// Per-thread CPSR flags
//////////////////////////

reg [3:0] cpsr [0:3];   // cpsr[t] = {N, Z, C, V}

// Forward declarations for MEM stage outputs (used for CPSR update)
wire        mem_set_flags;
wire        mem_N, mem_Z, mem_C, mem_V;
wire [1:0]  mem_thread_id;

always @(posedge clk) begin
    if (reset_signal) begin
        cpsr[0] <= 4'd0;
        cpsr[1] <= 4'd0;
        cpsr[2] <= 4'd0;
        cpsr[3] <= 4'd0;
    end else if (mem_set_flags) begin
        cpsr[mem_thread_id] <= {mem_N, mem_Z, mem_C, mem_V};
    end
end

assign dbg_cpsr_0 = cpsr[0];
assign dbg_cpsr_1 = cpsr[1];
assign dbg_cpsr_2 = cpsr[2];
assign dbg_cpsr_3 = cpsr[3];

// Select the correct thread's CPSR for the ID stage condition evaluator
wire cpsr_N_id = cpsr[ifid_thread_id][3];
wire cpsr_Z_id = cpsr[ifid_thread_id][2];
wire cpsr_C_id = cpsr[ifid_thread_id][1];
wire cpsr_V_id = cpsr[ifid_thread_id][0];

//////////////////////////
// ID stage
//////////////////////////

wire [63:0] id_R1, id_R2;
wire [63:0] id_sign_ext;
wire [3:0]  id_WReg1;
wire        id_WRegEn, id_WMemEn, id_RMemEn;
wire        id_ctrl_mem2reg;
wire        id_alusrc;
wire [3:0]  id_ALU_op;
wire        id_set_flags;
wire [4:0]  id_shift_amt;
wire [1:0]  id_shift_type;

// Writeback wires (from WB stage back to ID)
wire [63:0] wb_data;
wire [3:0]  wb_waddr;
wire        wb_wen;
wire [1:0]  wb_thread_id;

assign id_thread_id = ifid_thread_id;  // used by IF_stage for branch PC update

ID u_id(
    .clk(clk),
    .rst(reset_signal),
    .i_inst(ifid_inst),
    .waddr(wb_waddr),
    .wdata(wb_data),
    .i_WRegEn(wb_wen),
    .wb_thread_id(wb_thread_id),
    .ifid_pc(ifid_pc),
    .thread_id(ifid_thread_id),
    .r0data(id_R1),
    .r1data(id_R2),
    .o_sign_extended(id_sign_ext),
    .o_WReg1(id_WReg1),
    .o_WRegEn(id_WRegEn),
    .o_WMemEn(id_WMemEn),
    .o_RMemEn(id_RMemEn),
    .ctrl_branch(ctrl_branch),
    .ctrl_mem2reg(id_ctrl_mem2reg),
    .branch_addr(branch_addr),
    .alusrc(id_alusrc),
    .ALU_op(id_ALU_op),
    .o_set_flags(id_set_flags),
    .o_shift_amt(id_shift_amt),
    .o_shift_type(id_shift_type),
    // Per-thread CPSR (selected by ifid_thread_id)
    .cpsr_N(cpsr_N_id),
    .cpsr_Z(cpsr_Z_id),
    .cpsr_C(cpsr_C_id),
    .cpsr_V(cpsr_V_id)
);

//////////////////////////
// ID/EX pipeline register
//////////////////////////

wire [63:0] ex_R1, ex_R2, ex_sign_ext;
wire [3:0]  ex_WReg1;
wire        ex_WRegEn, ex_WMemEn, ex_RMemEn;
wire        ex_ctrl_mem2reg;
wire        ex_alusrc;
wire [3:0]  ex_ALU_op;
wire [4:0]  ex_shift_amt;
wire [1:0]  ex_shift_type;
wire        ex_set_flags;
wire [1:0]  ex_thread_id;

idex_reg u_idex(
    .clk(clk),
    .rst(reset_signal),
	 .start_stop(start_stop_signal),
    .i_R1(id_R1),
    .i_R2(id_R2),
    .i_sign_extended(id_sign_ext),
    .o_R1(ex_R1),
    .o_R2(ex_R2),
    .o_sign_extended(ex_sign_ext),
    .i_WReg1(id_WReg1),
    .i_WRegEn(id_WRegEn),
    .i_WMemEn(id_WMemEn),
    .i_RMemEn(id_RMemEn),
    .i_ctrl_mem2reg(id_ctrl_mem2reg),
    .o_WReg1(ex_WReg1),
    .o_WRegEn(ex_WRegEn),
    .o_WMemEn(ex_WMemEn),
    .o_RMemEn(ex_RMemEn),
    .o_ctrl_mem2reg(ex_ctrl_mem2reg),
    .i_alusrc(id_alusrc),
    .i_ALU_op(id_ALU_op),
    .i_shift_amt(id_shift_amt),
    .i_shift_type(id_shift_type),
    .i_set_flags(id_set_flags),
    .o_alusrc(ex_alusrc),
    .o_ALU_op(ex_ALU_op),
    .o_shift_amt(ex_shift_amt),
    .o_shift_type(ex_shift_type),
    .o_set_flags(ex_set_flags),
    .i_thread_id(ifid_thread_id),
    .o_thread_id(ex_thread_id)
);

//////////////////////////
// EX stage (combinational ? unchanged)
//////////////////////////

wire [63:0] ex_alu_result;
wire [63:0] ex_write_data;
wire        ex_flag_N, ex_flag_Z, ex_flag_C, ex_flag_V;

EX_stage u_ex(
    .R1(ex_R1),
    .R2(ex_R2),
    .sign_extended(ex_sign_ext),
    .alu_src(ex_alusrc),
    .ALU_op(ex_ALU_op),
    .shift_amt(ex_shift_amt),
    .shift_type(ex_shift_type),
    .alu_result(ex_alu_result),
    .write_data(ex_write_data),
    .flag_N(ex_flag_N),
    .flag_Z(ex_flag_Z),
    .flag_C(ex_flag_C),
    .flag_V(ex_flag_V)
);

//////////////////////////
// EX/MEM pipeline register
//////////////////////////

wire [63:0] mem_alu_result;
wire [63:0] mem_write_data;
wire [3:0]  mem_WReg1;
wire        mem_WRegEn, mem_WMemEn, mem_RMemEn;
wire        mem_ctrl_mem2reg;

exmem_reg u_exmem(
    .clk(clk),
    .rst(reset_signal),
	 .start_stop(start_stop_signal),
    .i_alu_result(ex_alu_result),
    .i_write_data(ex_write_data),
    .o_alu_result(mem_alu_result),
    .o_write_data(mem_write_data),
    .i_set_flags(ex_set_flags),
    .i_N(ex_flag_N),
    .i_Z(ex_flag_Z),
    .i_C(ex_flag_C),
    .i_V(ex_flag_V),
    .o_set_flags(mem_set_flags),
    .o_N(mem_N),
    .o_Z(mem_Z),
    .o_C(mem_C),
    .o_V(mem_V),
    .i_WReg1(ex_WReg1),
    .i_WRegEn(ex_WRegEn),
    .i_WMemEn(ex_WMemEn),
    .i_RMemEn(ex_RMemEn),
    .i_ctrl_mem2reg(ex_ctrl_mem2reg),
    .o_WReg1(mem_WReg1),
    .o_WRegEn(mem_WRegEn),
    .o_WMemEn(mem_WMemEn),
    .o_RMemEn(mem_RMemEn),
    .o_ctrl_mem2reg(mem_ctrl_mem2reg),
    .i_thread_id(ex_thread_id),
    .o_thread_id(mem_thread_id)
);

//////////////////////////
// MEM stage (DMEM dual-port BRAM + MEM/WB register)
//////////////////////////

	 localparam DMEM_AW = 8;         // 256 deep
	 localparam DMEM_DW = 64;

	

	wire dmem_hit = hit_dmem_addr | hit_dmem_data_lo | hit_dmem_data_hi | hit_dmem_cmd;
		
	reg [DMEM_AW-1:0] dmem_addr_reg;
	reg [(DMEM_DW/2)-1:0] dmem_data_reg_lo;
	reg [(DMEM_DW/2)-1:0] dmem_data_reg_hi;
	reg 	 dmem_we_pulse;

	
	always @(posedge clk) begin
		if (reset_signal) begin
			dmem_addr_reg <= {DMEM_AW{1'b0}};
			dmem_data_reg_lo <= {(DMEM_DW/2){1'b0}};
			dmem_data_reg_hi <= {(DMEM_DW/2){1'b0}};
			dmem_we_pulse <= 1'b0;
		end else begin
			dmem_we_pulse <= 1'b0;
			if (dmem_hit && wr_valid) begin
				if (hit_dmem_addr) dmem_addr_reg <= reg_data_in[DMEM_AW-1:0];
				if (hit_dmem_data_lo) dmem_data_reg_lo <= reg_data_in[31:0]; // low 32 bits
				if (hit_dmem_data_hi) dmem_data_reg_hi <= reg_data_in[31:0]; // upper 32 bits
				if (hit_dmem_cmd && reg_data_in[0]) dmem_we_pulse <= 1'b1;  // trigger write once
			end
		end
	end



wire [63:0] mem_data_out;
wire [63:0] mem_skip;
wire [3:0]  wb_reg;
wire        wb_reg_en;
wire        wb_ctrl_mem2reg;
wire [1:0]  memwb_thread_id;
wire [63:0] debug_dmem;

data_mem u_mem(
    .clk(clk),
    // Port A ? CPU datapath
    .addr(mem_alu_result),
    .dina(mem_write_data),
    .WMemEn(mem_WMemEn),
    .douta(mem_data_out),
    .skip_mem(mem_skip),
    // MEM/WB control
    .i_WRegEn(mem_WRegEn),
    .i_WReg1(mem_WReg1),
    .i_ctrl_mem2reg(mem_ctrl_mem2reg),
    .o_MRegEn(wb_reg_en),
    .o_WReg1(wb_reg),
    .o_ctrl_mem2reg(wb_ctrl_mem2reg),
    // Thread ID
    .i_thread_id(mem_thread_id),
    .o_thread_id(memwb_thread_id),
    // Port B ? PCI
    .web(dmem_we_pulse),
    .dinb({dmem_data_reg_hi,dmem_data_reg_lo}),
    .addrb(dmem_addr_reg),
    .doutb(dbug_mem)
);

//////////////////////////
// WB stage (combinational)
//////////////////////////

WB u_wb(
    .i_mem_data(mem_data_out),
    .i_skip_mem(mem_skip),
    .dout(wb_data),
    .i_WRegEn(wb_reg_en),
    .i_WReg1(wb_reg),
    .i_ctrl_mem2reg(wb_ctrl_mem2reg),
    .o_WRegEn(wb_wen),
    .o_WReg1(wb_waddr),
    .o_ctrl_mem2reg(),
    .i_thread_id(memwb_thread_id),
    .o_thread_id(wb_thread_id)
);

//Logic Analyzer and Debugging
	 localparam LA_DEPTH = 2048;              
	 localparam LA_AW    = 11;                

	 reg [LA_AW-1:0] la_wr_ptr;
	 wire la_hit = hit_la_addr | hit_la_read_lo | hit_la_read_hi | hit_la_ctrl;
	 reg [LA_AW-1:0] la_addr_reg;

		always @(posedge clk) begin
		  if (reset_signal) begin
			 la_wr_ptr <= 0;
			 la_addr_reg <= {LA_AW{1'b0}};
		  end else begin
		   if (start_stop_signal) la_wr_ptr <= la_wr_ptr + 1;
			if (la_hit && wr_valid) begin
			   if (hit_la_addr) la_addr_reg <= reg_data_in[LA_AW-1:0];
			 end
		  end
		end
		
	 wire[63:0] WB_data_history;
	 Logic_analyzer la1(
							.addra(la_wr_ptr),
							.addrb(la_addr_reg),
							.clka(clk),
							.clkb(clk),
							.dina(wb_data),
							.doutb(WB_data_history),
							.wea(wb_wen));

	
	 
	 wire rd_valid = reg_req_in && !reg_ack_in && reg_rd_wr_L_in;

	 wire [31:0] cpu_rdata = hit_dmem_read_lo ? debug_dmem[31:0] :
									 hit_dmem_read_hi ? debug_dmem[63:32] :
									 hit_la_read_lo ? WB_data_history[31:0] :
									 hit_la_read_hi ? WB_data_history[63:32] :
									 32'h0;

	 assign reg_data_out = (rd_valid && cpu_hit) ? cpu_rdata : reg_data_in;
	 
	assign reg_ack_out = (reg_req_in && !reg_ack_in && cpu_hit) ? 1'b1 : reg_ack_in; // acknowledge if it's for us and not already acked

endmodule
