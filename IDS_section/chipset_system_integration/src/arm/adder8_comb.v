////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 1995-2008 Xilinx, Inc.  All rights reserved.
////////////////////////////////////////////////////////////////////////////////
//   ____  ____ 
//  /   /\/   / 
// /___/  \  /    Vendor: Xilinx 
// \   \   \/     Version : 10.1
//  \   \         Application : sch2verilog
//  /   /         Filename : adder8_comb.vf
// /___/   /\     Timestamp : 02/12/2026 01:18:15
// \   \  /  \ 
//  \___\/\___\ 
//
//Command: C:\Xilinx\10.1\ISE\bin\nt\unwrapped\sch2verilog.exe -intstyle ise -family spartan3a -w C:/Xilinx/10.1/ISE/ISEexamples/Lab2_Adder/adder8_comb.sch adder8_comb.vf
//Design Name: adder8_comb
//Device: spartan3a
//Purpose:
//    This verilog netlist is translated from an ECS schematic.It can be 
//    synthesized and simulated, but it should not be modified. 
//
`timescale 1ns / 1ps

module adder8_comb(A, 
                   B, 
                   Cin, 
                   Cout, 
                   S);

    input [7:0] A;
    input [7:0] B;
    input Cin;
   output Cout;
   output [7:0] S;
   
   wire XLXN_6;
   wire XLXN_7;
   wire XLXN_8;
   wire XLXN_9;
   wire XLXN_10;
   wire XLXN_11;
   wire XLXN_12;
   
   full_adder XLXI_1 (.A(A[0]), 
                      .B(B[0]), 
                      .Cin(Cin), 
                      .Cout(XLXN_6), 
                      .S(S[0]));
   full_adder XLXI_2 (.A(A[1]), 
                      .B(B[1]), 
                      .Cin(XLXN_6), 
                      .Cout(XLXN_7), 
                      .S(S[1]));
   full_adder XLXI_3 (.A(A[2]), 
                      .B(B[2]), 
                      .Cin(XLXN_7), 
                      .Cout(XLXN_8), 
                      .S(S[2]));
   full_adder XLXI_4 (.A(A[3]), 
                      .B(B[3]), 
                      .Cin(XLXN_8), 
                      .Cout(XLXN_9), 
                      .S(S[3]));
   full_adder XLXI_5 (.A(A[4]), 
                      .B(B[4]), 
                      .Cin(XLXN_9), 
                      .Cout(XLXN_10), 
                      .S(S[4]));
   full_adder XLXI_6 (.A(A[5]), 
                      .B(B[5]), 
                      .Cin(XLXN_10), 
                      .Cout(XLXN_11), 
                      .S(S[5]));
   full_adder XLXI_7 (.A(A[6]), 
                      .B(B[6]), 
                      .Cin(XLXN_11), 
                      .Cout(XLXN_12), 
                      .S(S[6]));
   full_adder XLXI_8 (.A(A[7]), 
                      .B(B[7]), 
                      .Cin(XLXN_12), 
                      .Cout(Cout), 
                      .S(S[7]));
endmodule
