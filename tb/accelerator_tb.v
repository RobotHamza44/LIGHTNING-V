// accelerator_tb.v - self-checking test for accelerator.v
//
// 1. A hand-worked neuron: 200 x 5 + 0 x 7 + 100 x (-2) = 800.
// 2. The largest and smallest totals possible, to show nothing overflows.
// 3. 500 random layers. Every total is compared with a model that multiplies
//    and adds one step at a time. Saved results are checked too, and later
//    layers use them as inputs. Half of the layers are disturbed: the test
//    keeps sending start commands while it is busy, which must do nothing.
// Every layer must also take exactly the expected number of clock cycles.

`timescale 1ns/1ps

module accelerator_tb;

    reg         clk = 0, reset = 1, write = 0;
    reg  [14:0] addr = 0;
    reg  [31:0] write_data = 0;
    wire [31:0] read_data;

    accelerator dut (.clk(clk), .reset(reset), .write(write), .addr(addr[14:2]),
                     .write_data(write_data), .read_data(read_data));
    always #5 clk = !clk;

    integer checks = 0, errors = 0, seed = 1;
    integer i, n, layer, cycles;

    // The model: plain copies of the inputs, weights and totals
    integer inputs  [0:255];
    integer weights [0:8191];            // 32 * row + neuron
    integer totals  [0:31];

    task check;
        input integer got, want;
        begin
            checks = checks + 1;
            if (got !== want) begin
                errors = errors + 1;
                if (errors <= 10)
                    $display("ERROR layer %0d, item %0d: got %0d, expected %0d",
                             layer, n, got, want);
            end
        end
    endtask

    // One sw instruction
    task store;
        input [14:0] where;
        input [31:0] data;
        begin
            write = 1; addr = where; write_data = data;
            @(posedge clk); #1 write = 0;
        end
    endtask

    task set_inputs;                     // four inputs in one word
        input integer word;
        input [31:0] data;
        integer k;
        begin
            store(15'h1000 + 4 * word, data);
            for (k = 0; k < 4; k = k + 1) inputs[4 * word + k] = data[8*k +: 8];
        end
    endtask

    task set_weights;                    // four weights in one word
        input integer row, word;
        input [31:0] data;
        integer k;
        reg signed [7:0] weight;
        begin
            store(15'h4000 + 32 * row + 4 * word, data);
            for (k = 0; k < 4; k = k + 1) begin
                weight = data[8*k +: 8];
                weights[32 * row + 4 * word + k] = weight;
            end
        end
    endtask

    // Start a layer, wait, then compare everything with the model
    task run_layer;
        input integer first, last, save, shift, save_word, disturb;
        integer k, value;
        begin
            for (n = 0; n < 32; n = n + 1) begin
                totals[n] = 0;
                for (k = first; k <= last; k = k + 1)
                    totals[n] = totals[n] + weights[32 * k + n] * inputs[k];
            end
            if (save)
                for (n = 0; n < 32; n = n + 1) begin
                    value = totals[n] >>> shift;
                    inputs[(4 * save_word + n) % 256] =
                        value < 0 ? 0 : value > 255 ? 255 : value;
                end

            store(15'h0000, save_word << 24 | shift << 17 | save << 16
                            | last << 8 | first);
            addr = 0; #1;
            for (cycles = 0; read_data === 32'd1; cycles = cycles + 1) begin
                write = disturb; write_data = $random(seed);
                @(posedge clk) #1 write = 0;
            end
            n = -1; check(cycles, last - first + 2 + (save ? 8 : 0));
            for (n = 0; n < 32; n = n + 1) begin
                addr = 15'h2000 + 4 * n;
                #1 check(read_data, totals[n]);
            end
            if (save)
                for (n = 0; n < 256; n = n + 1)
                    check(dut.inputs[n / 4][8 * (n % 4) +: 8], inputs[n]);
        end
    endtask

    integer first, last;
    initial begin
        repeat (2) @(posedge clk);
        #1 reset = 0;

        layer = 0;                       // 1. The hand-worked neuron
        for (i = 0; i < 64; i = i + 1) set_inputs(i, 0);
        for (i = 0; i < 2048; i = i + 1) set_weights(i / 8, i % 8, 0);
        set_inputs(0, {8'd0, 8'd100, 8'd0, 8'd200});
        set_weights(0, 0, 32'd5);
        set_weights(1, 0, 32'd7);
        set_weights(2, 0, {24'd0, -8'sd2});
        run_layer(0, 2, 0, 0, 0, 0);
        addr = 15'h2000; #1 n = 0; check(read_data, 800);
        $display("Hand-worked neuron done: %0d checks, %0d errors", checks, errors);

        layer = 1;                       // 2. The extremes
        for (i = 0; i < 64; i = i + 1) set_inputs(i, 32'hFFFFFFFF);
        for (i = 0; i < 2048; i = i + 1)
            set_weights(i / 8, i % 8, i % 2 ? 32'h80808080 : 32'h7F7F7F7F);
        run_layer(0, 255, 0, 0, 0, 0);
        addr = 15'h2000; #1 n = 0; check(read_data, 256 * 255 * 127);
        addr = 15'h2010; #1 n = 4; check(read_data, -256 * 255 * 128);
        $display("Largest totals done:     %0d checks, %0d errors", checks, errors);

        for (i = 0; i < 64; i = i + 1) set_inputs(i, $random(seed));
        for (i = 0; i < 2048; i = i + 1) set_weights(i / 8, i % 8, $random(seed));
        for (layer = 2; layer < 502; layer = layer + 1) begin     // 3. Random layers
            for (i = 0; i < 8; i = i + 1) begin
                set_inputs($random(seed) & 63, $random(seed));
                set_weights($random(seed) & 255, $random(seed) & 7, $random(seed));
            end
            first = $random(seed) & 255;
            last  = $random(seed) & 255;
            if (last < first) begin i = first; first = last; last = i; end
            run_layer(first, last, $random(seed) & 1, ($random(seed) & 15) + 4,
                      $random(seed) & 63, $random(seed) & 1);
        end
        $display("Random layers done:      %0d checks, %0d errors", checks, errors);

        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("%0d TESTS FAILED", errors);
        $finish;
    end
endmodule
