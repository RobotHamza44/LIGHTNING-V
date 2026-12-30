// riscv_core.v - single-cycle RV32I processor
//
// This is the datapath drawing in Verilog: every block is connected here.
// Each instruction takes exactly one clock cycle.
//
// The processor stops (the PC holds and nothing is written) when it meets
//   ecall or ebreak                                 -> halted = 1
//   an invalid instruction or a misaligned address  -> halted = 1, fault = 1

`timescale 1ns/1ps

module riscv_core (
    input  wire        clk,
    input  wire        reset,            // synchronous; starts at address 0

    output reg  [31:0] pc,               // address of the current instruction
    output wire [31:0] pc_after_edge,    // what the PC will be after the next edge
    input  wire [31:0] instr,            // from instruction memory

    output wire [31:0] dmem_addr,        // data memory
    output wire [31:0] dmem_write_data,
    output wire [3:0]  dmem_byte_enable,
    output wire        dmem_write,
    output wire        dmem_read,
    input  wire [31:0] dmem_read_data,

    output wire        halted,
    output wire        fault
);

    // ---- Program counter: 32 flip-flops ---------------------------------
    wire [31:0] next_pc;

    assign pc_after_edge = reset  ? 32'b0 :
                           halted ? pc    :
                                    next_pc;

    always @(posedge clk) pc <= pc_after_edge;

    // ---- Split the instruction into its fields --------------------------
    wire [6:0] opcode = instr[6:0];
    wire [4:0] rd     = instr[11:7];
    wire [2:0] funct3 = instr[14:12];
    wire [4:0] rs1    = instr[19:15];
    wire [4:0] rs2    = instr[24:20];
    wire [6:0] funct7 = instr[31:25];

    // ---- Control --------------------------------------------------------
    wire       reg_write, alu_src, mem_read, mem_write;
    wire       branch, jump, jump_reg, stop, illegal_op;
    wire [2:0] imm_src, result_src;
    wire [3:0] alu_control;

    control u_control (
        .opcode(opcode), .funct3(funct3), .funct7(funct7),
        .reg_write(reg_write), .imm_src(imm_src), .alu_src(alu_src),
        .alu_control(alu_control), .mem_read(mem_read), .mem_write(mem_write),
        .result_src(result_src), .branch(branch), .jump(jump),
        .jump_reg(jump_reg), .stop(stop), .illegal(illegal_op)
    );

    // ecall is 00000073 and ebreak is 00100073. Anything else is invalid.
    wire bad_system = stop && (instr != 32'h00000073) && (instr != 32'h00100073);
    wire illegal    = illegal_op || bad_system;

    // ---- Registers ------------------------------------------------------
    wire [31:0] read_data1, read_data2;
    reg  [31:0] result;

    regfile u_regfile (
        .clk(clk), .write_enable(reg_write && !halted && !reset),
        .rs1(rs1), .rs2(rs2), .rd(rd), .write_data(result),
        .read_data1(read_data1), .read_data2(read_data2)
    );

    // ---- Constant, ALU input multiplexer and ALU ------------------------
    wire [31:0] imm, alu_b, alu_result;
    wire [31:0] address;                 // rs1 + constant: loads, stores, jalr
    wire        zero;

    imm_gen u_imm_gen (.instr(instr[31:7]), .imm_src(imm_src), .imm(imm));

    assign alu_b = alu_src ? imm : read_data2;             // ALUSrc

    alu u_alu (.a(read_data1), .b(alu_b), .alu_control(alu_control),
               .result(alu_result), .adder_result(address), .zero(zero));

    // ---- Data memory ----------------------------------------------------
    wire [31:0] load_data;
    wire        mem_misaligned;

    load_store u_load_store (
        .funct3(funct3), .offset(address[1:0]),
        .store_data(read_data2), .mem_word(dmem_read_data),
        .write_word(dmem_write_data), .byte_enable(dmem_byte_enable),
        .load_data(load_data), .misaligned(mem_misaligned)
    );

    assign dmem_addr  = address;
    assign dmem_write = mem_write && !halted && !reset;
    assign dmem_read  = mem_read  && !halted && !reset;

    // ---- Next PC --------------------------------------------------------
    wire [31:0] pc_plus4  = pc + 32'd4;
    wire [31:0] pc_target = pc + imm;

    // beq and bne subtract, so zero = 1 means "equal".
    // blt and the others compare, so zero = 1 means "NOT less than".
    reg taken;
    always @(*) begin
        case (funct3)
            3'b000:  taken =  zero;      // beq
            3'b001:  taken = !zero;      // bne
            3'b100:  taken = !zero;      // blt
            3'b101:  taken =  zero;      // bge
            3'b110:  taken = !zero;      // bltu
            3'b111:  taken =  zero;      // bgeu
            default: taken = 1'b0;
        endcase
    end

    assign next_pc = jump_reg                    ? {address[31:1], 1'b0} :
                     (jump || (branch && taken)) ? pc_target :
                                                   pc_plus4;

    // ---- Result multiplexer: what goes back to the registers ------------
    always @(*) begin
        case (result_src)
            3'd0:    result = alu_result;
            3'd1:    result = load_data;     // loads
            3'd2:    result = pc_plus4;      // jal, jalr: return address
            3'd3:    result = pc_target;     // auipc
            3'd4:    result = imm;           // lui
            default: result = 32'b0;
        endcase
    end

    // ---- Stopping -------------------------------------------------------
    wire bad_mem_addr = (mem_read || mem_write) && mem_misaligned;
    wire bad_jump     = (next_pc[1:0] != 2'b00);

    assign fault  = illegal || bad_mem_addr || bad_jump;
    assign halted = stop || fault;

endmodule
