`timescale 1ns / 1ps

// What goes wrong without the nops (chapter 33, outlook to chapters 34 and 35):
// the SAME pipelined CPU runs the ORIGINAL counter program from chapter 26 (program.hex),
// which works perfectly on the single-cycle and the multi-cycle CPU.
//
// Two things go wrong:
//   - data hazard:    "add x1, x1, x2" reads x2 before "addi x2, x0, 1" has written it,
//                     "sw" and "bne" read x1 before "add" has written it
//   - control hazard: the 3 instructions behind "bne" are executed even when the branch
//                     is taken, among them "beq x0, x0, done" at 0x18
//
// The testbench prints every store and every branch decision for 40 cycles and then
// compares the result with what the program SHOULD do. The FAILED at the end is expected.
module hazard_tb;
    reg clk = 0, rst = 1;
    always #5 clk = ~clk;

    cpu #(.PROGRAM("program.hex")) dut (.clk(clk), .rst(rst));

    wire [31:0] x1   = dut.rf.regs[1];
    wire [31:0] mem4 = dut.dmem.mem[1];

    integer cycles = 0, writes = 0;

    always @(posedge clk)
        if (!rst) begin
            cycles = cycles + 1;
            if (dut.ex_mem_mem_write) begin
                writes = writes + 1;
                $display("cycle %2d  sw  at 0x%02h stores %0d  (should be %0d)",
                         cycles, dut.ex_mem_pc[7:0], dut.ex_mem_rd2, writes);
            end
            if (dut.ex_mem_branch)
                $display("cycle %2d  %s at 0x%02h %s  -> next fetch from 0x%02h",
                         cycles, dut.ex_mem_inst[12] ? "bne" : "beq", dut.ex_mem_pc[7:0],
                         dut.pc_src ? "taken    " : "not taken", dut.pc_next[7:0]);
        end

    initial begin
        #12 rst = 0;
        #400;                                   // 40 cycles: more than enough for 33 instructions

        $display("");
        $display("after 40 cycles: x1 = %0d, memory[4] = %0d, %0d stores", x1, mem4, writes);
        if (x1 == 10 && mem4 == 10 && writes == 10)
            $display("PASSED (unexpected!)");
        else
            $display("FAILED as expected: should be x1 = 10, memory[4] = 10, 10 stores.");
        $display("The pipeline needs hazard handling: chapter 34 (data) and chapter 35 (control).");
        $finish;
    end
endmodule
