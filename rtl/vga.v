// vga.v - stores the 160 x 120 picture and shows it on a VGA monitor
//
// The monitor is 640 x 480 at 60 pictures per second, so each of our pixels
// becomes a 4 x 4 block. The picture is sent one dot per clock (25 MHz), from
// left to right and top to bottom, with a pause after every line and picture.

`timescale 1ns/1ps

module vga (
    input  wire        clk,              // 25 MHz

    input  wire        pixel_write,      // from the processor
    input  wire [14:0] pixel_index,      // 160 * y + x
    input  wire [7:0]  pixel_color,

    output reg         hsync,            // both pulses are active low
    output reg         vsync,
    output reg         visible,          // 1 while inside the picture
    output wire [7:0]  red,
    output wire [7:0]  green,
    output wire [7:0]  blue
);

    // Standard timing: visible, front gap, sync pulse, back gap
    localparam H_VISIBLE = 640, H_SYNC = 656, H_SYNC_END = 752, H_TOTAL = 800;
    localparam V_VISIBLE = 480, V_SYNC = 490, V_SYNC_END = 492, V_TOTAL = 525;

    reg [9:0] h = 10'd0;                 // dot in the line
    reg [9:0] v = 10'd0;                 // line in the picture

    always @(posedge clk) begin
        if (h == H_TOTAL - 1) begin
            h <= 10'd0;
            v <= (v == V_TOTAL - 1) ? 10'd0 : v + 10'd1;
        end else begin
            h <= h + 10'd1;
        end
    end

    // 160 * y + x, using 160 = 128 + 32
    wire [7:0]  x = h[9:2];
    wire [6:0]  y = v[8:2];
    wire [14:0] read_index = {1'b0, y, 7'b0} + {3'b0, y, 5'b0} + {7'b0, x};

    // The picture. One side writes while the other reads.
    reg [7:0] picture [0:19199];
    reg [7:0] color;

    always @(posedge clk) begin
        if (pixel_write && pixel_index < 15'd19200)
            picture[pixel_index] <= pixel_color;
    end

    // Reading takes one clock, so the timing signals wait one clock as well
    always @(posedge clk) begin
        color   <= picture[read_index];
        hsync   <= !(h >= H_SYNC && h < H_SYNC_END);
        vsync   <= !(v >= V_SYNC && v < V_SYNC_END);
        visible <= (h < H_VISIBLE) && (v < V_VISIBLE);
    end

    // Stretch 3, 3 and 2 bits to 8 by repeating them. Black outside the picture.
    assign red   = visible ? {color[7:5], color[7:5], color[7:6]} : 8'd0;
    assign green = visible ? {color[4:2], color[4:2], color[4:3]} : 8'd0;
    assign blue  = visible ? {4{color[1:0]}}                      : 8'd0;

endmodule
