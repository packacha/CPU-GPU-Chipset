//============================================================================
// core_top.v — Pipelined processor core
// 4-stage pipeline: FETCH → DECODE → EXECUTE → WRITEBACK
// Stall-only hazard handling (no forwarding)
//============================================================================
`timescale 1ns / 1ps
`include "gpu_params.vh"

module core_top (
    input         clk,
    input         rst,

    // Thread identity (from dispatcher)
    input  [31:0] thread_id,
    input  [31:0] block_id,
    input  [31:0] block_dim,

    // Status
    output        halted,

    // Instruction Memory interface
    output [`IMEM_ADDR_W-1:0] imem_addr,
    output                    imem_rd_en,
    input  [`INSTR_WIDTH-1:0] imem_data,

    // Data Memory interface
    output [`DMEM_ADDR_W-1:0] dmem_addr,
    output [`DATA_WIDTH-1:0]  dmem_wr_data,
    output                    dmem_wr_en,
    input  [`DATA_WIDTH-1:0]  dmem_rd_data
);

    //------------------------------------------------------------------------
    // Pipeline control signals from hazard unit
    //------------------------------------------------------------------------
    wire stall;
    wire flush;

    //------------------------------------------------------------------------
    // IMEM read enable — hold output during stall
    //------------------------------------------------------------------------
    assign imem_rd_en = !stall;

    //------------------------------------------------------------------------
    // IF/ID pipeline register outputs
    //------------------------------------------------------------------------
    wire [`INSTR_WIDTH-1:0] ifid_instruction;
    wire [`PC_WIDTH-1:0]    ifid_pc;
    wire                    ifid_valid;

    //------------------------------------------------------------------------
    // Decode stage outputs (into ID/EX pipeline register)
    //------------------------------------------------------------------------
    wire [3:0]  dec_alu_op;
    wire        dec_reg_write;
    wire        dec_mem_read;
    wire        dec_mem_write;
    wire        dec_is_fma;
    wire [1:0]  dec_branch_type;
    wire        dec_use_imm;
    wire [2:0]  dec_dtype;
    wire        dec_is_halt;

    wire [`REG_ADDR_W-1:0]  dec_rd;
    wire [`REG_ADDR_W-1:0]  dec_rs1_addr;
    wire [`REG_ADDR_W-1:0]  dec_rs2_addr;
    wire [`REG_ADDR_W-1:0]  dec_rs3_addr;
    wire [`DATA_WIDTH-1:0]  dec_rs1_data;
    wire [`DATA_WIDTH-1:0]  dec_rs2_data;
    wire [`DATA_WIDTH-1:0]  dec_rs3_data;
    wire [`DATA_WIDTH-1:0]  dec_imm_ext;
    wire [`PC_WIDTH-1:0]    dec_pc;

    //------------------------------------------------------------------------
    // ID/EX pipeline register outputs
    //------------------------------------------------------------------------
    wire [3:0]  idex_alu_op;
    wire        idex_reg_write;
    wire        idex_mem_read;
    wire        idex_mem_write;
    wire        idex_is_fma;
    wire [1:0]  idex_branch_type;
    wire        idex_use_imm;
    wire [2:0]  idex_dtype;
    wire        idex_is_halt;

    wire [`REG_ADDR_W-1:0]  idex_rd;
    wire [`REG_ADDR_W-1:0]  idex_rs1_addr;
    wire [`REG_ADDR_W-1:0]  idex_rs2_addr;
    wire [`DATA_WIDTH-1:0]  idex_rs1_data;
    wire [`DATA_WIDTH-1:0]  idex_rs2_data;
    wire [`DATA_WIDTH-1:0]  idex_rs3_data;
    wire [`DATA_WIDTH-1:0]  idex_imm_ext;
    wire [`PC_WIDTH-1:0]    idex_pc;

    //------------------------------------------------------------------------
    // Execute stage outputs
    //------------------------------------------------------------------------
    wire [`DATA_WIDTH-1:0]  ex_result;
    wire                    ex_branch_taken;
    wire [`PC_WIDTH-1:0]    ex_branch_target;
    wire                    ex_busy;

    //------------------------------------------------------------------------
    // EX/WB pipeline register outputs
    //------------------------------------------------------------------------
    wire        exwb_reg_write;
    wire        exwb_mem_read;
    wire [`REG_ADDR_W-1:0]  exwb_rd;
    wire [`DATA_WIDTH-1:0]  exwb_alu_result;
    wire                    exwb_is_halt;

    //------------------------------------------------------------------------
    // Writeback stage outputs
    //------------------------------------------------------------------------
    wire                    wb_reg_write;
    wire [`REG_ADDR_W-1:0]  wb_rd;
    wire [`DATA_WIDTH-1:0]  wb_data;

    //------------------------------------------------------------------------
    // Program Counter
    //------------------------------------------------------------------------
    program_counter u_pc (
        .clk           (clk),
        .rst           (rst),
        .stall         (stall),
        .branch_en     (ex_branch_taken),
        .branch_target (ex_branch_target),
        .pc_out        (imem_addr)
    );

    //------------------------------------------------------------------------
    // Fetch Stage — IMEM synchronous output IS the IF/ID instruction register
    // fetch_stage only tracks PC and valid metadata alongside it
    //------------------------------------------------------------------------
    assign ifid_instruction = imem_data;

    fetch_stage u_fetch (
        .clk       (clk),
        .rst       (rst),
        .stall     (stall),
        .flush     (flush),
        .pc_in     (imem_addr),
        .pc_out    (ifid_pc),
        .valid_out (ifid_valid)
    );

    //------------------------------------------------------------------------
    // Decode Stage (includes decoder + register file + ID/EX register)
    //------------------------------------------------------------------------
    decode_stage u_decode (
        .clk             (clk),
        .rst             (rst),
        .stall           (stall),
        .flush           (flush),
        // From IF/ID
        .instruction     (ifid_instruction),
        .pc_in           (ifid_pc),
        .valid_in        (ifid_valid),
        // Thread identity for special registers
        .thread_id       (thread_id),
        .block_id        (block_id),
        .block_dim       (block_dim),
        // Writeback port (from WB stage)
        .wb_reg_write    (wb_reg_write),
        .wb_rd           (wb_rd),
        .wb_data         (wb_data),
        // Decoded outputs → ID/EX
        .alu_op_out      (dec_alu_op),
        .reg_write_out   (dec_reg_write),
        .mem_read_out    (dec_mem_read),
        .mem_write_out   (dec_mem_write),
        .is_fma_out      (dec_is_fma),
        .branch_type_out (dec_branch_type),
        .use_imm_out     (dec_use_imm),
        .dtype_out       (dec_dtype),
        .is_halt_out     (dec_is_halt),
        .rd_out          (dec_rd),
        .rs1_addr_out    (dec_rs1_addr),
        .rs2_addr_out    (dec_rs2_addr),
        .rs3_addr_out    (dec_rs3_addr),
        .rs1_data_out    (dec_rs1_data),
        .rs2_data_out    (dec_rs2_data),
        .rs3_data_out    (dec_rs3_data),
        .imm_ext_out     (dec_imm_ext),
        .pc_out          (dec_pc)
    );

    //------------------------------------------------------------------------
    // ID/EX Pipeline Register
    //------------------------------------------------------------------------
    pipeline_reg_idex u_idex (
        .clk             (clk),
        .rst             (rst),
        .stall           (stall),
        .flush           (flush | (stall & ~ex_busy)),
        // Inputs from decode
        .alu_op_in       (dec_alu_op),
        .reg_write_in    (dec_reg_write),
        .mem_read_in     (dec_mem_read),
        .mem_write_in    (dec_mem_write),
        .is_fma_in       (dec_is_fma),
        .branch_type_in  (dec_branch_type),
        .use_imm_in      (dec_use_imm),
        .dtype_in        (dec_dtype),
        .is_halt_in      (dec_is_halt),
        .rd_in           (dec_rd),
        .rs1_addr_in     (dec_rs1_addr),
        .rs2_addr_in     (dec_rs2_addr),
        .rs1_data_in     (dec_rs1_data),
        .rs2_data_in     (dec_rs2_data),
        .rs3_data_in     (dec_rs3_data),
        .imm_ext_in      (dec_imm_ext),
        .pc_in           (dec_pc),
        // Outputs to execute
        .alu_op_out      (idex_alu_op),
        .reg_write_out   (idex_reg_write),
        .mem_read_out    (idex_mem_read),
        .mem_write_out   (idex_mem_write),
        .is_fma_out      (idex_is_fma),
        .branch_type_out (idex_branch_type),
        .use_imm_out     (idex_use_imm),
        .dtype_out       (idex_dtype),
        .is_halt_out     (idex_is_halt),
        .rd_out          (idex_rd),
        .rs1_addr_out    (idex_rs1_addr),
        .rs2_addr_out    (idex_rs2_addr),
        .rs1_data_out    (idex_rs1_data),
        .rs2_data_out    (idex_rs2_data),
        .rs3_data_out    (idex_rs3_data),
        .imm_ext_out     (idex_imm_ext),
        .pc_out          (idex_pc)
    );

    //------------------------------------------------------------------------
    // Execute Stage
    //------------------------------------------------------------------------
    execute_stage u_execute (
        .clk           (clk),
        .rst           (rst),
        .alu_op        (idex_alu_op),
        .is_fma        (idex_is_fma),
        .branch_type   (idex_branch_type),
        .use_imm       (idex_use_imm),
        .dtype         (idex_dtype),
        .mem_write     (idex_mem_write),
        .rs1_data      (idex_rs1_data),
        .rs2_data      (idex_rs2_data),
        .rs3_data      (idex_rs3_data),
        .imm_ext       (idex_imm_ext),
        .pc_in         (idex_pc),
        // Outputs
        .result        (ex_result),
        .branch_taken  (ex_branch_taken),
        .branch_target (ex_branch_target),
        // DMEM interface
        .dmem_addr     (dmem_addr),
        .dmem_wr_data  (dmem_wr_data),
        .dmem_wr_en    (dmem_wr_en),
        // FMA busy
        .ex_busy       (ex_busy)
    );

    //------------------------------------------------------------------------
    // EX/WB Pipeline Register
    //------------------------------------------------------------------------
    pipeline_reg_exwb u_exwb (
        .clk            (clk),
        .rst            (rst),
        .stall          (ex_busy),
        // Inputs from execute
        .reg_write_in   (idex_reg_write),
        .mem_read_in    (idex_mem_read),
        .rd_in          (idex_rd),
        .alu_result_in  (ex_result),
        .is_halt_in     (idex_is_halt),
        // Outputs to writeback
        .reg_write_out  (exwb_reg_write),
        .mem_read_out   (exwb_mem_read),
        .rd_out         (exwb_rd),
        .alu_result_out (exwb_alu_result),
        .is_halt_out    (exwb_is_halt)
    );

    //------------------------------------------------------------------------
    // Writeback Stage
    //------------------------------------------------------------------------
    writeback_stage u_writeback (
        .reg_write_in  (exwb_reg_write),
        .mem_read      (exwb_mem_read),
        .rd_in         (exwb_rd),
        .alu_result    (exwb_alu_result),
        .mem_data      (dmem_rd_data),
        // Outputs
        .reg_write_out (wb_reg_write),
        .rd_out        (wb_rd),
        .data_out      (wb_data)
    );

    //------------------------------------------------------------------------
    // Hazard Unit (stall-only, no forwarding)
    //------------------------------------------------------------------------
    hazard_unit u_hazard (
        // Decode-stage source registers
        .de_rs1        (dec_rs1_addr),
        .de_rs2        (dec_rs2_addr),
        .de_rs3        (dec_rs3_addr),
        .de_is_fma     (dec_is_fma),
        // Execute-stage destination
        .ex_rd         (idex_rd),
        .ex_reg_write  (idex_reg_write),
        .ex_mem_read   (idex_mem_read),
        // Writeback-stage destination
        .wb_rd         (exwb_rd),
        .wb_reg_write  (exwb_reg_write),
        // Branch
        .branch_taken  (ex_branch_taken),
        // FMA busy
        .ex_busy       (ex_busy),
        // Outputs
        .stall         (stall),
        .flush         (flush)
    );

    //------------------------------------------------------------------------
    // Halt detection — sticky: once HALT reaches WB, stay halted
    //------------------------------------------------------------------------
    reg halted_r;
    always @(posedge clk) begin
        if (rst)
            halted_r <= 1'b0;
        else if (exwb_is_halt)
            halted_r <= 1'b1;
    end
    assign halted = halted_r || exwb_is_halt;

endmodule
