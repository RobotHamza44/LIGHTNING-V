// riscv_top.v - the processor connected to its two memories
//
// Both memories start with the same program file, so constants stored next
// to the code can also be read as data.

`timescale 1ns/1ps

module riscv_top #(
    parameter WORDS     = 4096,          // size of each memory (4096 = 16 KB)
    parameter INIT_FILE = ""
) (
    input  wire        clk,
    input  wire        reset,
    output wire        halted,
    output wire        fault,
    output wire [31:0] debug_pc          // where the program is now
);

    wire [31:0] pc_after_edge, instr, dmem_addr, dmem_write_data, dmem_read_data;
    wire [3:0]  dmem_byte_enable;
    wire        dmem_write;

    riscv_core core (
        .clk(clk), .reset(reset),
        .pc(debug_pc), .pc_after_edge(pc_after_edge), .instr(instr),
        .dmem_addr(dmem_addr), .dmem_write_data(dmem_write_data),
        .dmem_byte_enable(dmem_byte_enable), .dmem_write(dmem_write),
        .dmem_read(), .dmem_read_data(dmem_read_data),
        .halted(halted), .fault(fault)
    );

    imem #(.WORDS(WORDS), .INIT_FILE(INIT_FILE)) u_imem (
        .clk(clk), .next_addr(pc_after_edge), .instr(instr)
    );

    dmem #(.WORDS(WORDS), .INIT_FILE(INIT_FILE)) u_dmem (
        .clk(clk), .write_enable(dmem_write), .byte_enable(dmem_byte_enable),
        .addr(dmem_addr), .write_data(dmem_write_data),
        .read_data(dmem_read_data)
    );

endmodule
