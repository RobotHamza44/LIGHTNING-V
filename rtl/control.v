// control.v - control logic: the control table turned into hardware
//
// Looks at the instruction and sets every multiplexer select and write
// enable. Purely combinational.

`timescale 1ns/1ps

module control (
    input  wire [6:0] opcode,
    input  wire [2:0] funct3,
    input  wire [6:0] funct7,
    output reg        reg_write,     // 1 = save a result in rd
    output reg  [2:0] imm_src,       // which constant format (see imm_gen.v)
    output reg        alu_src,       // ALU second input: 0 = rs2, 1 = constant
    output reg  [3:0] alu_control,   // ALU operation (see alu.v)
    output reg        mem_read,      // 1 = load
    output reg        mem_write,     // 1 = store
    output reg  [2:0] result_src,    // what goes back to the registers
    output reg        branch,        // 1 = conditional branch
    output reg        jump,          // 1 = jal
    output reg        jump_reg,      // 1 = jalr
    output reg        stop,          // 1 = ecall or ebreak
    output reg        illegal        // 1 = not a valid RV32I instruction
);

    // Opcodes
    localparam OP_REG    = 7'b0110011;   // add, sub, and, ...
    localparam OP_IMM    = 7'b0010011;   // addi, andi, ...
    localparam OP_LOAD   = 7'b0000011;   // lb, lh, lw, lbu, lhu
    localparam OP_STORE  = 7'b0100011;   // sb, sh, sw
    localparam OP_BRANCH = 7'b1100011;   // beq, bne, blt, bge, bltu, bgeu
    localparam OP_JAL    = 7'b1101111;
    localparam OP_JALR   = 7'b1100111;
    localparam OP_LUI    = 7'b0110111;
    localparam OP_AUIPC  = 7'b0010111;
    localparam OP_FENCE  = 7'b0001111;
    localparam OP_SYSTEM = 7'b1110011;   // ecall, ebreak

    // Constant formats
    localparam IMM_I = 3'd0, IMM_S = 3'd1, IMM_B = 3'd2,
               IMM_U = 3'd3, IMM_J = 3'd4;

    // Result multiplexer
    localparam RES_ALU    = 3'd0;        // ALU answer
    localparam RES_MEM    = 3'd1;        // value loaded from memory
    localparam RES_PC4    = 3'd2;        // PC + 4, the return address
    localparam RES_TARGET = 3'd3;        // PC + constant, for auipc
    localparam RES_IMM    = 3'd4;        // the constant itself, for lui

    // ALU operations used here by name
    localparam ALU_ADD = 4'b0000, ALU_SUB  = 4'b1000,
               ALU_SLT = 4'b0010, ALU_SLTU = 4'b0011;

    always @(*) begin
        // Safe defaults: do nothing. Setting every output here also
        // guarantees that no latch is created.
        reg_write   = 1'b0;
        imm_src     = IMM_I;
        alu_src     = 1'b0;
        alu_control = ALU_ADD;
        mem_read    = 1'b0;
        mem_write   = 1'b0;
        result_src  = RES_ALU;
        branch      = 1'b0;
        jump        = 1'b0;
        jump_reg    = 1'b0;
        stop        = 1'b0;
        illegal     = 1'b0;

        case (opcode)
            OP_REG: begin
                reg_write   = 1'b1;
                alu_control = {funct7[5], funct3};
                // Bit 30 is only allowed for sub and sra.
                illegal     = !(funct7 == 7'b0000000 ||
                               (funct7 == 7'b0100000 &&
                                (funct3 == 3'b000 || funct3 == 3'b101)));
            end

            OP_IMM: begin
                reg_write   = 1'b1;
                alu_src     = 1'b1;
                // For addi and most others, bit 30 is part of the constant.
                // Only shift-right uses it to choose srli or srai.
                alu_control = {(funct3 == 3'b101) && funct7[5], funct3};
                illegal     = (funct3 == 3'b001 && funct7 != 7'b0000000) ||
                              (funct3 == 3'b101 && funct7 != 7'b0000000 &&
                                                   funct7 != 7'b0100000);
            end

            OP_LOAD: begin
                reg_write  = 1'b1;
                alu_src    = 1'b1;           // address = rs1 + constant
                mem_read   = 1'b1;
                result_src = RES_MEM;
                illegal    = (funct3 == 3'b011 || funct3 == 3'b110 ||
                              funct3 == 3'b111);
            end

            OP_STORE: begin
                imm_src   = IMM_S;
                alu_src   = 1'b1;            // address = rs1 + constant
                mem_write = 1'b1;
                illegal   = (funct3 > 3'b010);
            end

            OP_BRANCH: begin
                imm_src = IMM_B;
                branch  = 1'b1;
                case (funct3)
                    3'b000, 3'b001: alu_control = ALU_SUB;    // beq, bne
                    3'b100, 3'b101: alu_control = ALU_SLT;    // blt, bge
                    3'b110, 3'b111: alu_control = ALU_SLTU;   // bltu, bgeu
                    default:        illegal     = 1'b1;
                endcase
            end

            OP_JAL: begin
                reg_write  = 1'b1;
                imm_src    = IMM_J;
                result_src = RES_PC4;
                jump       = 1'b1;
            end

            OP_JALR: begin
                reg_write  = 1'b1;
                alu_src    = 1'b1;           // target = rs1 + constant
                result_src = RES_PC4;
                jump_reg   = 1'b1;
                illegal    = (funct3 != 3'b000);
            end

            OP_LUI: begin
                reg_write  = 1'b1;
                imm_src    = IMM_U;
                result_src = RES_IMM;
            end

            OP_AUIPC: begin
                reg_write  = 1'b1;
                imm_src    = IMM_U;
                result_src = RES_TARGET;
            end

            // One instruction finishes before the next starts, so there is
            // nothing to put in order and fence does nothing. (fence.i, with
            // funct3 = 001, is a separate extension and is not supported.)
            OP_FENCE: illegal = (funct3 != 3'b000);

            // ecall and ebreak stop the processor. Which one it was, and
            // the remaining bits, are checked in riscv_core.v.
            OP_SYSTEM: begin
                stop    = (funct3 == 3'b000);
                illegal = (funct3 != 3'b000);
            end

            default: illegal = 1'b1;
        endcase
    end

endmodule
