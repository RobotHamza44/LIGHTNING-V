// regfile.v - the 32 registers, each 32 bits wide
//
// Two registers can be read at the same time as one is written.
// Reading is combinational. Writing happens on the rising clock edge.
// Register 0 always reads as zero, as RISC-V requires.

`timescale 1ns/1ps

module regfile (
    input  wire        clk,
    input  wire        write_enable,   // RegWrite
    input  wire [4:0]  rs1,            // register number to read on port 1
    input  wire [4:0]  rs2,            // register number to read on port 2
    input  wire [4:0]  rd,             // register number to write
    input  wire [31:0] write_data,
    output wire [31:0] read_data1,
    output wire [31:0] read_data2
);

    reg [31:0] registers [1:31];       // x0 needs no storage

    always @(posedge clk) begin
        if (write_enable && rd != 5'd0)
            registers[rd] <= write_data;
    end

    assign read_data1 = (rs1 == 5'd0) ? 32'b0 : registers[rs1];
    assign read_data2 = (rs2 == 5'd0) ? 32'b0 : registers[rs2];

endmodule
