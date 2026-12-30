// alu.v - Arithmetic Logic Unit for a 32-bit RISC-V (RV32I) processor
//
// Purely combinational: no clock and no memory. When an input changes,
// the outputs settle to the new answer.
//
// alu_control is {instruction bit 30, funct3} for register math such as
// add and sub, so the control logic can mostly pass those bits through.
// (For addi, bit 30 belongs to the constant, so control must send 0.)

`timescale 1ns/1ps

module alu (
    input  wire [31:0] a,            // first number  (from register rs1)
    input  wire [31:0] b,            // second number (from the ALUSrc mux)
    input  wire [3:0]  alu_control,  // which operation to do
    output reg  [31:0] result,       // the answer
    output wire [31:0] adder_result, // straight from the adder (see below)
    output wire        zero          // 1 when result is 0 (beq will use this)
);

    localparam ALU_ADD  = 4'b0000;   // a + b
    localparam ALU_SUB  = 4'b1000;   // a - b
    localparam ALU_SLL  = 4'b0001;   // shift left
    localparam ALU_SLT  = 4'b0010;   // 1 if a < b, signed
    localparam ALU_SLTU = 4'b0011;   // 1 if a < b, unsigned
    localparam ALU_XOR  = 4'b0100;   // a ^ b
    localparam ALU_SRL  = 4'b0101;   // shift right, fill with 0
    localparam ALU_SRA  = 4'b1101;   // shift right, copy the sign bit
    localparam ALU_OR   = 4'b0110;   // a | b
    localparam ALU_AND  = 4'b0111;   // a & b

    // One adder does add, subtract and both compares.
    // Two's complement: a - b = a + (~b) + 1.
    wire        subtract = (alu_control == ALU_SUB) ||
                           (alu_control == ALU_SLT) ||
                           (alu_control == ALU_SLTU);
    wire [31:0] b_adder  = subtract ? ~b : b;
    wire [32:0] sum      = {1'b0, a} + {1'b0, b_adder} + {32'b0, subtract};

    // Loads, stores and jalr only ever add, and data memory needs its address
    // early. This output lets them skip the shifter and the multiplexer below.
    assign adder_result = sum[31:0];

    // Signed compare: if the signs differ, the negative number is smaller.
    // If they match, a - b cannot overflow, so its sign gives the answer.
    wire less_signed   = (a[31] != b[31]) ? a[31] : sum[31];

    // Unsigned compare: no carry out of a - b means a was smaller.
    wire less_unsigned = ~sum[32];

    // Shifts use only the low 5 bits of b, giving 0 to 31 places.
    wire [4:0] shamt = b[4:0];

    // The output multiplexer: pick one answer.
    always @(*) begin
        case (alu_control)
            ALU_ADD:  result = sum[31:0];
            ALU_SUB:  result = sum[31:0];
            ALU_SLL:  result = a << shamt;
            ALU_SLT:  result = {31'b0, less_signed};
            ALU_SLTU: result = {31'b0, less_unsigned};
            ALU_XOR:  result = a ^ b;
            ALU_SRL:  result = a >> shamt;
            ALU_SRA:  result = $signed(a) >>> shamt;
            ALU_OR:   result = a | b;
            ALU_AND:  result = a & b;
            default:  result = 32'b0;   // unused codes; also avoids a latch
        endcase
    end

    assign zero = (result == 32'b0);

endmodule
