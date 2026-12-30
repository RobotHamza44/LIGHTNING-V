// accelerator.v - works out one layer of a neural network, 32 neurons at a time
//
// A neuron multiplies every input by a weight and adds up the results:
//
//     total = input 0 x weight 0  +  input 1 x weight 1  +  ...
//
// The processor would do this one step at a time. This block has 32
// multipliers and 32 running totals, one pair for each neuron. Every clock
// cycle it shows the next input to all 32 at once, so a layer with 196 inputs
// takes about 196 cycles, however many of the neurons are used.
//
// The processor stays in charge. It uses ordinary sw and lw, whole words only:
//
//   Address      Contents
//   3000_0000    Write: start a layer (see below). Read: 1 while busy
//   3000_1000    256 inputs, each 0 to 255, four in a word. Write only
//   3000_2000    32 totals, one in a word. Read only
//   3000_4000    256 rows of 32 weights, each -128 to 127, four in a word.
//                Row i belongs to input i. Write only
//
//   To start:    bits 7-0     first input
//                bits 15-8    last input
//                bit 16       1 = also save the results as new inputs, so that
//                             the next layer can use them
//                bits 21-17   saving: shift each total right by this much
//                bits 29-24   saving: the word of inputs to start at
//
// Wait until it is no longer busy before reading totals or writing anything.

`timescale 1ns/1ps

module accelerator (
    input  wire        clk,
    input  wire        reset,
    input  wire        write,            // the processor is storing a word here
    input  wire [14:2] addr,
    input  wire [31:0] write_data,
    output wire [31:0] read_data
);
    localparam NEURONS = 32;
    // The largest total is 256 inputs x 255 x 128 = 8,355,840, which just fits
    // in 24 bits with a sign, so a total can never overflow.
    localparam BITS = 24;

    wire write_start   = write && (addr[14:12] == 3'b000);
    wire write_inputs  = write && (addr[14:12] == 3'b001);
    wire write_weights = write && (addr[14:13] == 2'b10);

    // ---- Control: a state machine with 4 states -------------------------
    localparam IDLE = 2'd0,              // waiting for the processor
               RUN  = 2'd1,              // reading one input per cycle
               LAST = 2'd2,              // adding the last one
               SAVE = 2'd3;              // saving 4 results per cycle

    reg [1:0] state;
    reg [7:0] index, last_index;         // which input is being read
    reg       save;
    reg [4:0] shift;
    reg [5:0] save_word;
    reg [2:0] group;                     // which 4 results are being saved
    reg       add;                       // the memories have an answer ready

    wire start = write_start && (state == IDLE);

    always @(posedge clk) begin
        add <= (state == RUN);
        if (reset) begin
            state <= IDLE;
        end else begin
            case (state)
                IDLE: if (start) begin
                    index      <= write_data[7:0];
                    last_index <= write_data[15:8];
                    save       <= write_data[16];
                    shift      <= write_data[21:17];
                    save_word  <= write_data[29:24];
                    state      <= RUN;
                end
                RUN: begin
                    index <= index + 8'd1;
                    if (index == last_index) state <= LAST;
                end
                LAST: begin
                    group <= 3'd0;
                    state <= save ? SAVE : IDLE;
                end
                SAVE: begin
                    group     <= group + 3'd1;
                    save_word <= save_word + 6'd1;
                    if (group == 3'd7) state <= IDLE;
                end
            endcase
        end
    end

    // ---- Memories: both answer one cycle after they get "index" ---------
    // Inputs are written by the processor, or by this block when it saves
    wire        saving = (state == SAVE);
    wire [31:0] results;                 // 4 results to save
    wire [5:0]  input_addr = saving ? save_word : addr[7:2];
    wire [31:0] input_data = saving ? results   : write_data;
    reg  [31:0] inputs [0:63];
    reg  [31:0] input_word;
    reg  [1:0]  input_byte;
    always @(posedge clk) begin
        if (saving || write_inputs) inputs[input_addr] <= input_data;
        input_word <= inputs[index[7:2]];
        input_byte <= index[1:0];
    end
    wire [7:0] value = input_word[8*input_byte +: 8];

    // The processor writes 4 weights at a time, but all 32 in a row have to
    // come out together. So there are 8 memories side by side.
    wire [8*NEURONS-1:0] weights;
    genvar i;
    generate
        for (i = 0; i < NEURONS / 4; i = i + 1) begin : bank
            reg [31:0] rows [0:255];
            reg [31:0] row;
            always @(posedge clk) begin
                if (write_weights && addr[4:2] == i) rows[addr[12:5]] <= write_data;
                row <= rows[index];
            end
            assign weights[32*i +: 32] = row;
        end
    endgenerate

    // ---- 32 neurons: each has its own multiplier and running total ------
    reg signed [BITS-1:0] total [0:NEURONS-1];
    generate
        for (i = 0; i < NEURONS; i = i + 1) begin : neuron
            wire signed [7:0]  weight  = weights[8*i +: 8];
            wire signed [16:0] product = weight * $signed({1'b0, value});
            always @(posedge clk) begin
                if (start)    total[i] <= {BITS{1'b0}};
                else if (add) total[i] <= total[i] + {{(BITS-17){product[16]}}, product};
            end
        end
    endgenerate

    // ---- Results: shift right, then limit to 0-255 ----------------------
    // Turning negative totals into 0 is the step called ReLU.
    generate
        for (i = 0; i < 4; i = i + 1) begin : result
            wire [4:0] which = {group, 2'b00} + i;
            wire signed [BITS-1:0] scaled = total[which] >>> shift;
            assign results[8*i +: 8] = scaled[BITS-1]       ? 8'd0   :
                                       |scaled[BITS-2:8]    ? 8'd255 :
                                                              scaled[7:0];
        end
    endgenerate

    // ---- What a load sees -----------------------------------------------
    wire [BITS-1:0] chosen = total[addr[6:2]];
    assign read_data = addr[13] ? {{(32-BITS){chosen[BITS-1]}}, chosen}
                                : {31'd0, state != IDLE};
endmodule
