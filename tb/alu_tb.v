// alu_tb.v - self-checking test for alu.v
//
// 1. Hand-worked cases with the expected answer typed in.
// 2. Every operation on every pair of 12 tricky values (0, -1, largest, ...).
// 3. 10,000 random input pairs for every operation.
// Parts 2 and 3 compare the ALU with "expected", a second version written a
// different way, so one mistake is unlikely to appear in both.

`timescale 1ns/1ps

module alu_tb;

    reg  [31:0] a, b;
    reg  [3:0]  alu_control;
    wire [31:0] result, adder_result;
    wire        zero;

    integer checks, errors, i, j, k, seed;
    reg [3:0]  ops    [0:9];
    reg [31:0] tricky [0:11];

    alu dut (.a(a), .b(b), .alu_control(alu_control),
             .result(result), .adder_result(adder_result), .zero(zero));

    function [31:0] expected;
        input [3:0]  op;
        input [31:0] x, y;
        integer n;
        integer sx, sy;              // integers are signed in Verilog
        begin
            sx = x;
            sy = y;
            expected = x;
            case (op)
                4'b0000: expected = x + y;
                4'b1000: expected = x - y;
                4'b0010: expected = (sx < sy) ? 1 : 0;
                4'b0011: expected = (x < y) ? 1 : 0;
                4'b0100: expected = (x | y) & ~(x & y);
                4'b0110: expected = ~(~x & ~y);
                4'b0111: expected = ~(~x | ~y);
                // Shifts: move one place at a time
                4'b0001: for (n = 0; n < y[4:0]; n = n + 1)
                             expected = {expected[30:0], 1'b0};
                4'b0101: for (n = 0; n < y[4:0]; n = n + 1)
                             expected = {1'b0, expected[31:1]};
                4'b1101: for (n = 0; n < y[4:0]; n = n + 1)
                             expected = {expected[31], expected[31:1]};
                default: expected = 0;
            endcase
        end
    endfunction

    task check;
        input [3:0]  op;
        input [31:0] x, y, want;
        begin
            alu_control = op;
            a = x;
            b = y;
            #1;                      // let the logic settle
            checks = checks + 1;
            // !== also catches unknown (x) outputs. For add and subtract, the
            // direct output of the adder must match as well.
            if (result !== want || zero !== (want == 0) ||
                (op[2:0] == 3'b000 && adder_result !== want)) begin
                errors = errors + 1;
                if (errors <= 20)
                    $display("FAIL op=%b a=%h b=%h result=%h expected=%h zero=%b",
                             op, x, y, result, want, zero);
            end
        end
    endtask

    initial begin
        checks = 0;
        errors = 0;
        seed   = 2277;

        ops[0] = 4'b0000; ops[1] = 4'b1000; ops[2] = 4'b0001; ops[3] = 4'b0010;
        ops[4] = 4'b0011; ops[5] = 4'b0100; ops[6] = 4'b0101; ops[7] = 4'b1101;
        ops[8] = 4'b0110; ops[9] = 4'b0111;

        tricky[0] = 32'h00000000; tricky[1]  = 32'h00000001;
        tricky[2] = 32'hFFFFFFFF; tricky[3]  = 32'h7FFFFFFF;
        tricky[4] = 32'h80000000; tricky[5]  = 32'h80000001;
        tricky[6] = 32'h0000001F; tricky[7]  = 32'h00000020;
        tricky[8] = 32'hAAAAAAAA; tricky[9]  = 32'h55555555;
        tricky[10]= 32'h0000FFFF; tricky[11] = 32'hFFFF0000;

        // Part 1: hand-worked cases
        check(4'b0000, 20, 7, 27);                          // addi example
        check(4'b0000, 32'hFFFFFFFF, 1, 0);                 // -1 + 1 = 0
        check(4'b1000, 20, 6, 14);
        check(4'b1000, 6, 20, 32'hFFFFFFF2);                // -14
        check(4'b1000, 9, 9, 0);                            // equal: zero = 1
        check(4'b0010, 32'hFFFFFFFF, 1, 1);                 // -1 < 1
        check(4'b0011, 32'hFFFFFFFF, 1, 0);                 // 4294967295 > 1
        check(4'b0010, 32'h80000000, 32'h7FFFFFFF, 1);      // overflow case
        check(4'b0111, 4'b1100, 4'b1010, 4'b1000);
        check(4'b0110, 4'b1100, 4'b1010, 4'b1110);
        check(4'b0100, 4'b1100, 4'b1010, 4'b0110);
        check(4'b0001, 3, 4, 48);                           // 3 x 16
        check(4'b0101, 32'h80000000, 4, 32'h08000000);      // fills with 0
        check(4'b1101, 32'h80000000, 4, 32'hF8000000);      // copies the sign
        check(4'b0001, 1, 32, 1);                           // 32 uses 5 bits: 0
        check(4'b1111, 5, 5, 0);                            // unused code
        $display("Hand-worked cases done: %0d checks, %0d errors", checks, errors);

        // Part 2: tricky values
        for (k = 0; k < 10; k = k + 1)
            for (i = 0; i < 12; i = i + 1)
                for (j = 0; j < 12; j = j + 1)
                    check(ops[k], tricky[i], tricky[j],
                          expected(ops[k], tricky[i], tricky[j]));
        $display("Tricky values done:     %0d checks, %0d errors", checks, errors);

        // Part 3: random values
        for (k = 0; k < 10; k = k + 1)
            for (i = 0; i < 10000; i = i + 1) begin
                a = $random(seed);
                b = $random(seed);
                check(ops[k], a, b, expected(ops[k], a, b));
            end
        $display("Random values done:     %0d checks, %0d errors", checks, errors);

        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d errors", errors);
        $finish;
    end

endmodule
