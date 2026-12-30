// imm_gen.v - immediate generator
//
// Each instruction format stores its constant in different bits. This block
// collects those bits, puts them in order and stretches the constant to 32
// bits by copying the top bit (sign extension), so negatives stay negative.

`timescale 1ns/1ps

module imm_gen (
    input  wire [31:7] instr,          // the opcode bits are not needed
    input  wire [2:0]  imm_src,        // which format
    output reg  [31:0] imm
);

    localparam IMM_I = 3'd0;           // addi, lw, jalr
    localparam IMM_S = 3'd1;           // sw
    localparam IMM_B = 3'd2;           // beq
    localparam IMM_U = 3'd3;           // lui, auipc
    localparam IMM_J = 3'd4;           // jal

    always @(*) begin
        case (imm_src)
            IMM_I:   imm = {{20{instr[31]}}, instr[31:20]};
            IMM_S:   imm = {{20{instr[31]}}, instr[31:25], instr[11:7]};
            // Branch and jump distances are always even, so bit 0 is not stored.
            IMM_B:   imm = {{19{instr[31]}}, instr[31], instr[7],
                            instr[30:25], instr[11:8], 1'b0};
            IMM_U:   imm = {instr[31:12], 12'b0};
            IMM_J:   imm = {{11{instr[31]}}, instr[31], instr[19:12],
                            instr[20], instr[30:21], 1'b0};
            default: imm = 32'b0;
        endcase
    end

endmodule
