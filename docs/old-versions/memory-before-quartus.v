// memory.v - instruction memory and data memory
//
// Reading is combinational, because a single-cycle processor must fetch an
// instruction, and maybe load data, within the same clock cycle. Writing
// happens on the rising clock edge.
//
// Only the address bits needed for WORDS are used, so higher addresses wrap
// around. WORDS must be a power of two.

`timescale 1ns/1ps

module imem #(
    parameter WORDS     = 4096,
    parameter INIT_FILE = ""           // hex file, one 32-bit word per line
) (
    input  wire [31:0] addr,
    output wire [31:0] instr
);
    localparam BITS = $clog2(WORDS);

    reg [31:0] mem [0:WORDS-1];
    initial if (INIT_FILE != "") $readmemh(INIT_FILE, mem);

    assign instr = mem[addr[BITS+1:2]];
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
    output wire [31:0] read_data
);
    localparam BITS = $clog2(WORDS);

    reg [31:0] mem [0:WORDS-1];
    initial if (INIT_FILE != "") $readmemh(INIT_FILE, mem);

    wire [BITS-1:0] index = addr[BITS+1:2];

    always @(posedge clk) begin
        if (write_enable) begin
            if (byte_enable[0]) mem[index][7:0]   <= write_data[7:0];
            if (byte_enable[1]) mem[index][15:8]  <= write_data[15:8];
            if (byte_enable[2]) mem[index][23:16] <= write_data[23:16];
            if (byte_enable[3]) mem[index][31:24] <= write_data[31:24];
        end
    end

    assign read_data = mem[index];
endmodule
