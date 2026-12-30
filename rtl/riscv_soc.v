// riscv_soc.v - the processor as a small computer: memory, screen, keys, timer
//               and AI accelerator
//
// The processor itself is unchanged. Programs reach the devices with ordinary
// lw and sw, because some addresses lead to a device instead of memory.
// This is called memory-mapped input/output.
//
//   Address      Device
//   0000_0000    Memory, 16 KB (program and data)
//   1000_0000    Screen, 160 x 120, one word per pixel, write only
//                address = 1000_0000 + 4 * (160 * y + x)
//                colour  = 8 bits: 3 red, 3 green, 2 blue
//   2000_0000    Keys, read only: bit 0 up, 1 down, 2 left, 3 right, 4 space
//   2000_0004    Frame counter, goes up by 1 every CYCLES_PER_FRAME clocks
//   2000_0008    Clock cycle counter
//   2000_000C    Pointer (mouse or finger): bits 7-0 x, bits 14-8 y,
//                bit 16 = 1 while pressed
//   3000_0000    AI accelerator. Its own addresses are in accelerator.v

`timescale 1ns/1ps

module riscv_soc #(
    parameter WORDS            = 4096,
    parameter PROGRAM_FILE     = "",     // hex file with the program to run
    parameter CYCLES_PER_FRAME = 50000
) (
    input  wire        clk,
    input  wire        reset,
    input  wire [4:0]  keys,
    input  wire [7:0]  pointer_x,        // set pointer_down to 0 if unused
    input  wire [6:0]  pointer_y,
    input  wire        pointer_down,

    // Pixel writes. The display keeps the picture.
    output wire        pixel_write,
    output wire [14:0] pixel_index,      // 160 * y + x
    output wire [7:0]  pixel_color,

    output wire        halted,
    output wire        fault
);

    wire [31:0] pc_after_edge, instr;
    wire [31:0] dmem_addr, dmem_write_data, ram_data, accelerator_data;
    reg  [31:0] dmem_read_data;
    wire [3:0]  dmem_byte_enable;
    wire        dmem_write;

    riscv_core core (
        .clk(clk), .reset(reset),
        .pc(), .pc_after_edge(pc_after_edge), .instr(instr),
        .dmem_addr(dmem_addr), .dmem_write_data(dmem_write_data),
        .dmem_byte_enable(dmem_byte_enable), .dmem_write(dmem_write),
        .dmem_read(), .dmem_read_data(dmem_read_data),
        .halted(halted), .fault(fault)
    );

    // ---- Address decoder: the top 4 bits choose the device --------------
    wire select_ram         = (dmem_addr[31:28] == 4'h0);
    wire select_screen      = (dmem_addr[31:28] == 4'h1);
    wire select_device      = (dmem_addr[31:28] == 4'h2);
    wire select_accelerator = (dmem_addr[31:28] == 4'h3);

    imem #(.WORDS(WORDS), .INIT_FILE(PROGRAM_FILE)) u_imem (
        .clk(clk), .next_addr(pc_after_edge), .instr(instr)
    );

    dmem #(.WORDS(WORDS), .INIT_FILE(PROGRAM_FILE)) u_dmem (
        .clk(clk), .write_enable(dmem_write && select_ram),
        .byte_enable(dmem_byte_enable), .addr(dmem_addr),
        .write_data(dmem_write_data), .read_data(ram_data)
    );

    accelerator u_accelerator (
        .clk(clk), .reset(reset),
        .write(dmem_write && select_accelerator), .addr(dmem_addr[14:2]),
        .write_data(dmem_write_data), .read_data(accelerator_data)
    );

    // ---- Screen ---------------------------------------------------------
    assign pixel_write = dmem_write && select_screen;
    assign pixel_index = dmem_addr[16:2];
    assign pixel_color = dmem_write_data[7:0];

    // ---- Keys and pointer: two flip-flops each, because they can change at
    //      any moment, not only on a clock edge ---------------------------
    reg [4:0]  keys_first, keys_stable;
    reg [15:0] pointer_first, pointer_stable;
    always @(posedge clk) begin
        keys_first     <= keys;
        keys_stable    <= keys_first;
        pointer_first  <= {pointer_down, pointer_y, pointer_x};
        pointer_stable <= pointer_first;
    end

    // ---- Counters -------------------------------------------------------
    reg [31:0] cycle_count, frame_count, frame_timer;
    always @(posedge clk) begin
        if (reset) begin
            cycle_count <= 32'd0;
            frame_count <= 32'd0;
            frame_timer <= 32'd0;
        end else begin
            cycle_count <= cycle_count + 32'd1;
            if (frame_timer == CYCLES_PER_FRAME - 1) begin
                frame_timer <= 32'd0;
                frame_count <= frame_count + 32'd1;
            end else begin
                frame_timer <= frame_timer + 32'd1;
            end
        end
    end

    // ---- What a load sees -----------------------------------------------
    always @(*) begin
        dmem_read_data = 32'd0;
        if (select_ram)
            dmem_read_data = ram_data;
        else if (select_accelerator)
            dmem_read_data = accelerator_data;
        else if (select_device)
            case (dmem_addr[3:2])
                2'd0:    dmem_read_data = {27'd0, keys_stable};
                2'd1:    dmem_read_data = frame_count;
                2'd2:    dmem_read_data = cycle_count;
                default: dmem_read_data = {15'd0, pointer_stable[15], 1'b0,
                                           pointer_stable[14:0]};
            endcase
    end

endmodule
