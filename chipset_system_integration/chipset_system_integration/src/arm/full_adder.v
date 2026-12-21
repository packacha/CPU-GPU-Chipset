////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 1995-2008 Xilinx, Inc.  All rights reserved.
////////////////////////////////////////////////////////////////////////////////
//   ____  ____ 
//  /   /\/   / 
// /___/  \  /    Vendor: Xilinx 
// \   \   \/     Version : 10.1
//  \   \         Application : sch2verilog
//  /   /         Filename : full_adder.vf
// /___/   /\     Timestamp : 02/12/2026 01:18:13
// \   \  /  \ 
//  \___\/\___\ 
//
//Command: C:\Xilinx\10.1\ISE\bin\nt\unwrapped\sch2verilog.exe -intstyle ise -family spartan3a -w C:/Xilinx/10.1/ISE/ISEexamples/Lab2_Adder/full_adder.sch full_adder.vf
//Design Name: full_adder
//Device: spartan3a
//Purpose:
//    This verilog netlist is translated from an ECS schematic.It can be 
//    synthesized and simulated, but it should not be modified. 
//
`timescale 1ns / 1ps

module full_adder(A, 
                  B, 
                  Cin, 
                  Cout, 
                  S);

    input A;
    input B;
    input Cin;
   output Cout;
   output S;
   
   wire XLXN_21;
   wire XLXN_22;
   wire XLXN_23;
   wire XLXN_25;
   
   XOR2 XLXI_1 (.I0(B), 
                .I1(A), 
                .O(XLXN_21));
   XOR2 XLXI_2 (.I0(Cin), 
                .I1(XLXN_21), 
                .O(S));
   AND2 XLXI_3 (.I0(B), 
                .I1(A), 
                .O(XLXN_22));
   AND2 XLXI_4 (.I0(Cin), 
                .I1(A), 
                .O(XLXN_23));
   AND2 XLXI_5 (.I0(Cin), 
                .I1(B), 
                .O(XLXN_25));
   OR3 XLXI_6 (.I0(XLXN_25), 
               .I1(XLXN_23), 
               .I2(XLXN_22), 
               .O(Cout));
endmodule
