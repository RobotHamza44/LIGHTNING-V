// de1_soc.v - the whole computer on a Terasic DE1-SoC board, playing Snake
//
//   VGA monitor         the screen
//   KEY3 KEY2 KEY1 KEY0 left, up, down, right
//   SW0                 space (flip it up, then down again)
//   SW9                 reset, while it is up
//   LEDR0, LEDR1        processor stopped, processor fault

`timescale 1ns/1ps

module de1_soc #(
    parameter PROGRAM_FILE = "../programs/snake/snake.hex"
) (
    input  wire       CLOCK_50,
    input  wire [3:0] KEY,               // 0 while pressed
    input  wire [9:0] SW,
    output wire [9:0] LEDR,

    output wire       VGA_CLK,
    output wire       VGA_HS,
    output wire       VGA_VS,
    output wire       VGA_BLANK_N,
    output wire       VGA_SYNC_N,
    output wire [7:0] VGA_R,
    output wire [7:0] VGA_G,
    output wire [7:0] VGA_B
);

    // Halve the 50 MHz clock. 25 MHz is what the monitor needs, and running
    // everything from one clock avoids passing signals between two clocks.
    reg clk = 1'b0;
    always @(posedge CLOCK_50) clk <= !clk;

    // Reset for the first few clocks after power-up, and while SW9 is up
    reg [3:0] reset_shift = 4'b1111;
    always @(posedge clk) reset_shift <= {reset_shift[2:0], SW[9]};
    wire reset = reset_shift[3];

    wire        pixel_write, halted, fault;
    wire [14:0] pixel_index;
    wire [7:0]  pixel_color;

    riscv_soc #(
        .PROGRAM_FILE(PROGRAM_FILE),
        .CYCLES_PER_FRAME(800 * 525)     // one VGA picture, about 1/60 second
    ) soc (
        .clk(clk), .reset(reset),
        .keys({SW[0], ~KEY[0], ~KEY[3], ~KEY[1], ~KEY[2]}),
        .pointer_x(8'd0), .pointer_y(7'd0), .pointer_down(1'b0),
        .pixel_write(pixel_write), .pixel_index(pixel_index),
        .pixel_color(pixel_color), .halted(halted), .fault(fault)
    );

    vga screen (
        .clk(clk),
        .pixel_write(pixel_write), .pixel_index(pixel_index),
        .pixel_color(pixel_color),
        .hsync(VGA_HS), .vsync(VGA_VS), .visible(VGA_BLANK_N),
        .red(VGA_R), .green(VGA_G), .blue(VGA_B)
    );

    // The board's video chip samples the colours on the rising edge of
    // VGA_CLK. Inverting the clock puts that edge in the middle of each dot.
    assign VGA_CLK    = !clk;
    assign VGA_SYNC_N = 1'b0;            // not used by VGA monitors
    assign LEDR       = {8'd0, fault, halted};

endmodule
