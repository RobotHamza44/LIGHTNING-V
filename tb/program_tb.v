// program_tb.v - loads a program, runs it until the processor stops, and
// shows the registers.
//
//   +hex=FILE     program to run (one 32-bit word per line, in hex)
//   +max=N        give up after N clock cycles (default 100000)
//   +trace=FILE   write one line per instruction, for comparison with the
//                 software model in tests/model.py
//   +quiet        print only the summary line

`timescale 1ns/1ps

module program_tb;

    reg  clk = 0, reset = 1;
    wire halted, fault;
    wire [31:0] pc;

    riscv_top dut (.clk(clk), .reset(reset), .halted(halted), .fault(fault),
                   .debug_pc(pc));

    always #5 clk = ~clk;

    reg [8*256:1] hex_file, trace_file;
    integer max_cycles, cycles, trace, i;

    // Shorter names for signals inside the processor
    wire        w_reg  = dut.core.u_regfile.write_enable && dut.core.rd != 0;
    wire [31:0] w_mask = {{8{dut.dmem_byte_enable[3]}}, {8{dut.dmem_byte_enable[2]}},
                          {8{dut.dmem_byte_enable[1]}}, {8{dut.dmem_byte_enable[0]}}};

    initial begin
        if (!$value$plusargs("hex=%s", hex_file)) begin
            $display("Give a program with +hex=FILE");
            $finish;
        end
        if (!$value$plusargs("max=%d", max_cycles)) max_cycles = 100000;
        trace = 0;
        if ($value$plusargs("trace=%s", trace_file)) trace = $fopen(trace_file, "w");

        // Start from all zeros so that every run is repeatable
        for (i = 0; i < 4096; i = i + 1) begin
            dut.u_imem.mem[i] = 0;
            dut.u_dmem.mem[i] = 0;
        end
        for (i = 1; i < 32; i = i + 1) dut.core.u_regfile.registers[i] = 0;
        $readmemh(hex_file, dut.u_imem.mem);
        $readmemh(hex_file, dut.u_dmem.mem);

        repeat (2) @(negedge clk);
        reset  = 0;
        cycles = 0;
        #1;
        while (halted === 1'b0 && cycles < max_cycles) begin
            if (trace != 0) begin
                $fwrite(trace, "%h %h", pc, dut.instr);
                if (w_reg)
                    $fwrite(trace, " x%0d=%h", dut.core.rd, dut.core.result);
                if (dut.dmem_write)
                    $fwrite(trace, " m[%h]=%h", dut.dmem_addr,
                            dut.dmem_write_data & w_mask);
                $fwrite(trace, "\n");
            end
            @(negedge clk); #1;
            cycles = cycles + 1;
        end
        if (trace != 0) begin
            $fwrite(trace, "end %h halted=%b fault=%b\n", pc, halted, fault);
            $fclose(trace);
        end

        if (!$test$plusargs("quiet"))
            for (i = 1; i < 32; i = i + 1)
                if (dut.core.u_regfile.registers[i] !== 0)
                    $display("x%0d = %0d (%h)", i,
                             $signed(dut.core.u_regfile.registers[i]),
                             dut.core.u_regfile.registers[i]);
        // gp (x3), a0 (x10) and a7 (x17) carry the result of the official tests
        $display("stopped=%b fault=%b cycles=%0d pc=%h gp=%0d a0=%0d a7=%0d",
                 halted, fault, cycles, pc,
                 dut.core.u_regfile.registers[3], dut.core.u_regfile.registers[10],
                 dut.core.u_regfile.registers[17]);
        $finish;
    end

endmodule
