// blocks_tb.v - self-checking tests for the smaller blocks:
// registers, immediate generator, control logic and load/store unit.

`timescale 1ns/1ps

module blocks_tb;

    integer checks = 0, errors = 0;
    integer i, j, seed = 2277;

    task check;
        input [8*20:1] name;
        input [31:0]   got, want;
        begin
            checks = checks + 1;
            if (got !== want) begin
                errors = errors + 1;
                if (errors <= 20)
                    $display("FAIL %0s: got %h, expected %h", name, got, want);
            end
        end
    endtask

    // ---- Registers ----
    reg         clk = 0, we = 0;
    reg  [4:0]  r1 = 0, r2 = 0, rd = 0;
    reg  [31:0] wd = 0;
    wire [31:0] rd1, rd2;
    reg  [31:0] copy [0:31];             // what each register should hold
    regfile u_rf (.clk(clk), .write_enable(we), .rs1(r1), .rs2(r2), .rd(rd),
                  .write_data(wd), .read_data1(rd1), .read_data2(rd2));

    // ---- Immediate generator ----
    reg  [31:0] ins;
    reg  [2:0]  isrc;
    wire [31:0] imm;
    reg  [31:0] v, want;
    imm_gen u_imm (.instr(ins[31:7]), .imm_src(isrc), .imm(imm));

    // ---- Control ----
    reg  [31:0] ci;
    wire reg_write, alu_src, mem_read, mem_write, branch, jump, jump_reg;
    wire stop, illegal;
    wire [2:0] imm_src, result_src;
    wire [3:0] alu_control;
    control u_ctl (.opcode(ci[6:0]), .funct3(ci[14:12]), .funct7(ci[31:25]),
        .reg_write(reg_write), .imm_src(imm_src), .alu_src(alu_src),
        .alu_control(alu_control), .mem_read(mem_read), .mem_write(mem_write),
        .result_src(result_src), .branch(branch), .jump(jump),
        .jump_reg(jump_reg), .stop(stop), .illegal(illegal));

    // One row of the control table. Signals that do not matter for an
    // instruction are left out by setting their "care" bit to 0.
    task row;
        input [8*20:1] name;
        input [31:0]   instruction;
        input          w_reg;
        input          c_imm;  input [2:0] w_imm;
        input          c_src;  input       w_src;
        input          c_alu;  input [3:0] w_alu;
        input          w_read, w_write;
        input          c_res;  input [2:0] w_res;
        input          w_branch, w_jump, w_jumpreg;
        begin
            ci = instruction; #1;
            check(name, {31'b0, reg_write}, {31'b0, w_reg});
            if (c_imm) check(name, {29'b0, imm_src}, {29'b0, w_imm});
            if (c_src) check(name, {31'b0, alu_src}, {31'b0, w_src});
            if (c_alu) check(name, {28'b0, alu_control}, {28'b0, w_alu});
            if (c_res) check(name, {29'b0, result_src}, {29'b0, w_res});
            check(name, {27'b0, mem_read, mem_write, branch, jump, jump_reg},
                        {27'b0, w_read, w_write, w_branch, w_jump, w_jumpreg});
            check(name, {30'b0, stop, illegal}, 0);
        end
    endtask

    task bad;                            // must be rejected
        input [31:0] instruction;
        begin
            ci = instruction; #1;
            check("illegal", {31'b0, illegal}, 1);
        end
    endtask

    // ---- Load/store unit ----
    reg  [2:0]  f3;
    reg  [1:0]  off;
    reg  [31:0] sd, mw;
    wire [31:0] ww, ld;
    wire [3:0]  be;
    wire        mis;
    load_store u_ls (.funct3(f3), .offset(off), .store_data(sd), .mem_word(mw),
                     .write_word(ww), .byte_enable(be), .load_data(ld),
                     .misaligned(mis));

    task load;
        input [2:0] f; input [1:0] o; input [31:0] w;
        begin f3 = f; off = o; #1; check("load", ld, w); end
    endtask

    task store;
        input [2:0] f; input [1:0] o; input [3:0] wbe; input [31:0] w;
        begin
            f3 = f; off = o; #1;
            check("store enable", {28'b0, be}, {28'b0, wbe});
            for (j = 0; j < 4; j = j + 1)
                if (wbe[j]) check("store byte", {24'b0, ww[8*j +: 8]},
                                                {24'b0, w[8*j +: 8]});
        end
    endtask

    initial begin
        // Registers: fill them, then 5,000 random writes and reads
        for (i = 0; i < 32; i = i + 1) begin
            rd = i; wd = 32'h1000 + i; we = 1; #1 clk = 1; #1 clk = 0;
            copy[i] = (i == 0) ? 0 : 32'h1000 + i;
        end
        for (i = 0; i < 5000; i = i + 1) begin
            rd = $random(seed); wd = $random(seed); we = $random(seed);
            r1 = (i % 3 == 0) ? rd : $random(seed); r2 = $random(seed); #1;
            check("read before edge", rd1, copy[r1]);
            check("read port 2", rd2, copy[r2]);
            clk = 1; #1;
            if (we && rd != 0) copy[rd] = wd;
            check("read after edge", rd1, copy[r1]);
            clk = 0; #1;
        end
        $display("Registers:           %0d checks, %0d errors", checks, errors);

        // Constants: hide a random constant in the instruction, get it back
        for (i = 0; i < 5000; i = i + 1) begin
            v = $random(seed); ins = $random(seed); isrc = i % 5;
            case (isrc)
                0: begin ins[31:20] = v[11:0];
                         want = $signed(v << 20) >>> 20; end
                1: begin ins[31:25] = v[11:5]; ins[11:7] = v[4:0];
                         want = $signed(v << 20) >>> 20; end
                2: begin ins[31] = v[12]; ins[7] = v[11];
                         ins[30:25] = v[10:5]; ins[11:8] = v[4:1];
                         want = $signed(v << 19) >>> 19; want[0] = 0; end
                3: begin ins[31:12] = v[31:12]; want = v & 32'hFFFFF000; end
                4: begin ins[31] = v[20]; ins[19:12] = v[19:12];
                         ins[20] = v[11]; ins[30:21] = v[10:1];
                         want = $signed(v << 11) >>> 11; want[0] = 0; end
            endcase
            #1 check("constant", imm, want);
        end
        $display("Immediate generator: %0d checks, %0d errors", checks, errors);

        // Control table. Columns: RegWrite, ImmSrc, ALUSrc, ALU operation,
        // MemRead, MemWrite, ResultSrc, Branch, Jump, JumpReg
        row("add",   32'h002081B3, 1, 0,0, 1,0, 1,4'b0000, 0,0, 1,0, 0,0,0);
        row("sub",   32'h402081B3, 1, 0,0, 1,0, 1,4'b1000, 0,0, 1,0, 0,0,0);
        row("sra",   32'h4020D1B3, 1, 0,0, 1,0, 1,4'b1101, 0,0, 1,0, 0,0,0);
        row("addi",  32'h00708293, 1, 1,0, 1,1, 1,4'b0000, 0,0, 1,0, 0,0,0);
        row("addi -1024", 32'hC0008293, 1, 1,0, 1,1, 1,4'b0000, 0,0, 1,0, 0,0,0);
        row("srai",  32'h4040D293, 1, 1,0, 1,1, 1,4'b1101, 0,0, 1,0, 0,0,0);
        row("lw",    32'h0080A303, 1, 1,0, 1,1, 1,4'b0000, 1,0, 1,1, 0,0,0);
        row("sw",    32'h0060A423, 0, 1,1, 1,1, 1,4'b0000, 0,1, 0,0, 0,0,0);
        row("beq",   32'h00208463, 0, 1,2, 1,0, 1,4'b1000, 0,0, 0,0, 1,0,0);
        row("blt",   32'h0020C463, 0, 1,2, 1,0, 1,4'b0010, 0,0, 0,0, 1,0,0);
        row("bgeu",  32'h0020F463, 0, 1,2, 1,0, 1,4'b0011, 0,0, 0,0, 1,0,0);
        row("jal",   32'h008000EF, 1, 1,4, 0,0, 0,0,       0,0, 1,2, 0,1,0);
        row("jalr",  32'h000080E7, 1, 1,0, 1,1, 1,4'b0000, 0,0, 1,2, 0,0,1);
        row("lui",   32'h123452B7, 1, 1,3, 0,0, 0,0,       0,0, 1,4, 0,0,0);
        row("auipc", 32'h12345297, 1, 1,3, 0,0, 0,0,       0,0, 1,3, 0,0,0);
        row("fence", 32'h0FF0000F, 0, 0,0, 0,0, 0,0,       0,0, 0,0, 0,0,0);
        ci = 32'h00000073; #1 check("ecall stops", {30'b0, stop, illegal}, 2);
        bad(32'h00000000);               // empty memory
        bad(32'hFFFFFFFF);
        bad(32'h022081B3);               // mul: not in RV32I
        bad(32'h4020F1B3);               // and, with bit 30 wrongly set
        bad(32'h40009293);               // slli, with bit 30 wrongly set
        bad(32'h0000B283);               // ld: 64-bit only
        bad(32'h0000B023);               // sd: 64-bit only
        bad(32'h0020A463);               // unused branch type
        bad(32'h00009067);               // jalr with wrong funct3
        $display("Control logic:       %0d checks, %0d errors", checks, errors);

        // Load/store, with memory word 8899AABB (byte 0 is BB)
        mw = 32'h8899AABB; sd = 32'h12345678;
        load(3'b000, 0, 32'hFFFFFFBB); load(3'b000, 3, 32'hFFFFFF88);
        load(3'b100, 0, 32'h000000BB); load(3'b100, 2, 32'h00000099);
        load(3'b001, 0, 32'hFFFFAABB); load(3'b001, 2, 32'hFFFF8899);
        load(3'b101, 0, 32'h0000AABB); load(3'b101, 2, 32'h00008899);
        load(3'b010, 0, 32'h8899AABB);
        store(3'b000, 0, 4'b0001, 32'h00000078);
        store(3'b000, 1, 4'b0010, 32'h00007800);
        store(3'b000, 2, 4'b0100, 32'h00780000);
        store(3'b000, 3, 4'b1000, 32'h78000000);
        store(3'b001, 0, 4'b0011, 32'h00005678);
        store(3'b001, 2, 4'b1100, 32'h56780000);
        store(3'b010, 0, 4'b1111, 32'h12345678);
        for (i = 0; i < 4; i = i + 1) begin
            off = i;
            f3 = 3'b000; #1 check("byte aligned", {31'b0, mis}, 0);
            f3 = 3'b001; #1 check("half aligned", {31'b0, mis}, i % 2);
            f3 = 3'b010; #1 check("word aligned", {31'b0, mis}, i != 0);
        end
        $display("Load/store unit:     %0d checks, %0d errors", checks, errors);

        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d errors", errors);
        $finish;
    end

endmodule
