`timescale 1ns / 1ps

module tb_4t_bubble_sort;

logic clk, rst;

logic        intf_wen_imem;
logic  [8:0] intf_addr_imem;
logic [31:0] intf_data_imem;

logic        web;
logic [63:0] dinb;
logic  [7:0] addrb;

pipeline_top dut(
    .clk(clk), .rst(rst),
    .intf_wen_imem(intf_wen_imem),
    .intf_addr_imem(intf_addr_imem),
    .intf_data_imem(intf_data_imem),
    .web(web), .dinb(dinb), .addrb(addrb)
);

always #5 clk = ~clk;

// Load instruction memory
task automatic load_imem(input logic [8:0] addr, input logic [31:0] data);
    @(negedge clk);
    intf_wen_imem=1; 
    intf_addr_imem=addr; 
    intf_data_imem=data;
    @(negedge clk);
    intf_wen_imem=0;
endtask

// Load data memory
task automatic load_dmem(input logic [7:0] addr, input logic [63:0] data);
    @(negedge clk);
    web=1; 
    addrb=addr; 
    dinb=data;
    @(negedge clk);
    web=0;
endtask

initial begin

    clk=0; 
    rst=1;
    intf_wen_imem=0; 
    web=0; 
    dinb=0; 
    addrb=0;

    @(negedge clk);

    //------------------ LOAD DATA ------------------
    load_dmem(8'h00, 64'd323);
    load_dmem(8'h04, 64'd123);
    load_dmem(8'h08, 64'hFFFFFFFFFFFFFE39); 
    load_dmem(8'h0C, 64'd2);
    load_dmem(8'h10, 64'd98);
    load_dmem(8'h14, 64'd125);
    load_dmem(8'h18, 64'd10);
    load_dmem(8'h1C, 64'd65);
    load_dmem(8'h20, 64'hFFFFFFFFFFFFFFC8); 
    load_dmem(8'h24, 64'd0);

    //------------------ LOAD INSTRUCTIONS ------------------

    load_imem(9'h000, 32'h30030009); 
    load_imem(9'h001, 32'h30010000); 

    load_imem(9'h002, 32'hC1300040); 
    load_imem(9'h003, 32'h80000004); 

    load_imem(9'h004, 32'h30020000); 
    load_imem(9'h005, 32'h23140000); 

    load_imem(9'h006, 32'hC2400028); 
    load_imem(9'h007, 32'hB2070002); 
    load_imem(9'h008, 32'h67050000); 
    load_imem(9'h009, 32'h67060004); 

    load_imem(9'h00A, 32'hA6590000); 
    load_imem(9'h00B, 32'h8900000C); 

    load_imem(9'h00C, 32'h77600000); 
    load_imem(9'h00D, 32'h77500004); 

    load_imem(9'h00E, 32'h32020001); 
    load_imem(9'h00F, 32'h8000FFDC); 

    load_imem(9'h010, 32'h31010001); 
    load_imem(9'h011, 32'h8000FFC4); 

    load_imem(9'h012, 32'h00000000); 

    // Safe parking area for other threads
    load_imem(9'h020, 32'h80000000); 

    @(negedge clk);
    rst = 0;

    @(negedge clk);

    dut.u_if.pc_reg[1] = 11'h080;
    dut.u_if.pc_reg[2] = 11'h080;
    dut.u_if.pc_reg[3] = 11'h080;

    // Debug: monitor Thread 0 only
    repeat(100) begin
        @(posedge clk);
        if (dut.id_thread_id == 2'b00) begin
            $display("[Thread 0] PC=%0d | wb_wen=%b wb_waddr=%0d wb_data=%0d",
                     dut.u_if.pc_reg[0], dut.wb_wen, dut.wb_waddr, dut.wb_data);
        end
    end

    repeat(4000) @(posedge clk);

    $display("=== Bubble Sort Result (N=10) ===");
    $display("addr 0  = %0d (expect -455)", $signed(dut.u_mem.mem[0]));
    $display("addr 4  = %0d (expect  -56)", $signed(dut.u_mem.mem[4]));
    $display("addr 8  = %0d (expect    0)", $signed(dut.u_mem.mem[8]));
    $display("addr 12 = %0d (expect    2)", $signed(dut.u_mem.mem[12]));
    $display("addr 16 = %0d (expect   10)", $signed(dut.u_mem.mem[16]));
    $display("addr 20 = %0d (expect   65)", $signed(dut.u_mem.mem[20]));
    $display("addr 24 = %0d (expect   98)", $signed(dut.u_mem.mem[24]));
    $display("addr 28 = %0d (expect  123)", $signed(dut.u_mem.mem[28]));
    $display("addr 32 = %0d (expect  125)", $signed(dut.u_mem.mem[32]));
    $display("addr 36 = %0d (expect  323)", $signed(dut.u_mem.mem[36]));
    $display("=================================");

    $finish;

end

endmodule
