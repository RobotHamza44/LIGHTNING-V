// load_store.v - handles byte (8-bit), half (16-bit) and word (32-bit) access
//
// Memory is built from 32-bit words. This block lines small values up with
// the right part of a word. The lowest-numbered byte is the least
// significant one ("little endian").

`timescale 1ns/1ps

module load_store (
    input  wire [2:0]  funct3,         // size, and signed or unsigned
    input  wire [1:0]  offset,         // address bits 1:0, the byte in the word
    input  wire [31:0] store_data,     // from register rs2
    input  wire [31:0] mem_word,       // the whole word read from memory
    output reg  [31:0] write_word,     // store data moved into position
    output reg  [3:0]  byte_enable,    // which of the 4 bytes to write
    output reg  [31:0] load_data,      // loaded value, stretched to 32 bits
    output reg         misaligned      // 1 = address does not suit the size
);

    // Move the wanted byte or half down to bit 0.
    wire [31:0] shifted = mem_word >> {offset, 3'b000};

    always @(*) begin
        case (funct3[1:0])
            2'b00: begin                                   // byte
                write_word  = {4{store_data[7:0]}};
                byte_enable = 4'b0001 << offset;
                misaligned  = 1'b0;
            end
            2'b01: begin                                   // half
                write_word  = {2{store_data[15:0]}};
                byte_enable = 4'b0011 << offset;
                misaligned  = offset[0];
            end
            default: begin                                 // word
                write_word  = store_data;
                byte_enable = 4'b1111;
                misaligned  = (offset != 2'b00);
            end
        endcase

        case (funct3)
            3'b000:  load_data = {{24{shifted[7]}},  shifted[7:0]};    // lb
            3'b001:  load_data = {{16{shifted[15]}}, shifted[15:0]};   // lh
            3'b100:  load_data = {24'b0, shifted[7:0]};                // lbu
            3'b101:  load_data = {16'b0, shifted[15:0]};               // lhu
            default: load_data = mem_word;                             // lw
        endcase
    end

endmodule
