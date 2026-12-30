// memory.sv - instruction memory and data memory
//
// Both are written so that Quartus builds them from the FPGA's memory blocks
// instead of ordinary logic. Those blocks only read on a clock edge, but a
// single-cycle processor needs its answer within the same cycle. So:
//
//   Instruction memory is given the NEXT PC. It reads on the same rising edge
//   that updates the PC, so the instruction and its address arrive together.
//
//   Data memory reads on the FALLING edge, halfway through the cycle. The
//   first half works out the address, and the second half uses the data.
//   Writing happens on the rising edge, at the end of the cycle.
//
// Only the address bits needed for WORDS are used, so higher addresses wrap
// around. WORDS must be a power of two.

`timescale 1ns/1ps

module imem #(
    parameter WORDS     = 4096,
    parameter INIT_FILE = ""           // hex file, one 32-bit word per line
) (
    input  wire        clk,
    input  wire [31:0] next_addr,      // the address the PC is about to hold
    output reg  [31:0] instr
);
    localparam BITS = $clog2(WORDS);

    reg [31:0] mem [0:WORDS-1];
    initial if (INIT_FILE != "") $readmemh(INIT_FILE, mem);

    always @(posedge clk) instr <= mem[next_addr[BITS+1:2]];
endmodule

module dmem #(
    parameter WORDS     = 4096,
    parameter INIT_FILE = ""
) (
    input  wire        clk,
    input  wire        write_enable,   // MemWrite
    input  wire [3:0]  byte_enable,
    input  wire [31:0] addr,
    input  wire [31:0] write_data,
    output reg  [31:0] read_data
);
    localparam BITS = $clog2(WORDS);

    // Each word is 4 separate bytes, so that sb and sh can change part of it
    logic [3:0][7:0] mem [0:WORDS-1];
    initial if (INIT_FILE != "") $readmemh(INIT_FILE, mem);

    wire [BITS-1:0] index = addr[BITS+1:2];

    always @(posedge clk) begin
        if (write_enable) begin
            if (byte_enable[0]) mem[index][0] <= write_data[7:0];
            if (byte_enable[1]) mem[index][1] <= write_data[15:8];
            if (byte_enable[2]) mem[index][2] <= write_data[23:16];
            if (byte_enable[3]) mem[index][3] <= write_data[31:24];
        end
    end

    always @(negedge clk) read_data <= mem[index];
endmodule
