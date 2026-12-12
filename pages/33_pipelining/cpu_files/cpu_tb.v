`timescale 1ns / 1ps

// Testbench for the pipelined CPU (chapter 33): runs the counter program with nops
// (program_nops.hex). One line per clock cycle shows which instruction is in which stage,
// like the pipeline diagram in the chapter. At the end, the result and the performance
// are checked and compared with chapters 31 and 32.
module cpu_tb;
    reg clk = 0, rst = 1;
    always #5 clk = ~clk;                       // simulation only: 10 ns per cycle

    cpu #(.PROGRAM("program_nops.hex")) dut (.clk(clk), .rst(rst));

    // copies of single array elements, so they appear in the waveform (see chapter 26)
    wire [31:0] x1   = dut.rf.regs[1];
    wire [31:0] x3   = dut.rf.regs[3];
    wire [31:0] mem4 = dut.dmem.mem[1];         // byte address 4 = word 1

    localparam TRACE_CYCLES = 30;               // how many cycles are printed
    localparam [31:0] BNE_ADDR = 32'h20;        // the program is done after the 10th bne

    // short name of an instruction for the diagram
    function [8*5-1:0] mnemonic(input [31:0] i);
        case (i[6:0])
            7'b0110011: case (i[14:12])
                            3'b000:  mnemonic = i[30] ? "sub" : "add";
                            3'b111:  mnemonic = "and";
                            3'b110:  mnemonic = "or";
                            default: mnemonic = "?";
                        endcase
            7'b0010011: mnemonic = (i == 32'h00000013) ? "nop" : "addi";
            7'b0000011: mnemonic = "lw";
            7'b0100011: mnemonic = "sw";
            7'b1100011: mnemonic = i[12] ? "bne" : "beq";
            default:    mnemonic = "-";          // empty stage after reset
        endcase
    endfunction

    // the instruction in the WB stage is the one that completes in this cycle
    wire [31:0] wb_inst  = dut.mem_wb_inst;
    wire        wb_nop   = (wb_inst == 32'h00000013) || (wb_inst == 0);
    wire        wb_bne   = (wb_inst[6:0] == 7'b1100011) && (dut.mem_wb_pc == BNE_ADDR);

    integer cycles = 0, useful = 0, nops = 0, bnes = 0, writes = 0, errors = 0;
    reg finished = 0;

    always @(posedge clk)
        if (!rst && !finished) begin
            cycles = cycles + 1;
            if (cycles <= TRACE_CYCLES)
                $display("cycle %3d   IF %-4s %02h   ID %-4s %02h   EX %-4s %02h   MEM %-4s %02h   WB %-4s %02h",
                         cycles,
                         mnemonic(dut.inst),        dut.pc[7:0],
                         mnemonic(dut.if_id_inst),  dut.if_id_pc[7:0],
                         mnemonic(dut.id_ex_inst),  dut.id_ex_pc[7:0],
                         mnemonic(dut.ex_mem_inst), dut.ex_mem_pc[7:0],
                         mnemonic(wb_inst),         dut.mem_wb_pc[7:0]);
            if (cycles == TRACE_CYCLES + 1) $display("...");

            // every store must write the next number
            if (dut.ex_mem_mem_write) begin
                writes = writes + 1;
                if (dut.ex_mem_rd2 !== writes) begin
                    errors = errors + 1;
                    $display("ERROR: store %0d writes %0d", writes, dut.ex_mem_rd2);
                end
            end

            // count the instructions that complete in WB
            if (wb_nop) begin
                if (wb_inst != 0) nops = nops + 1;
            end else
                useful = useful + 1;
            if (wb_bne) begin
                bnes = bnes + 1;
                if (bnes == 10) finished = 1;   // the last bne has left the pipeline
            end
        end

    initial begin
        $dumpfile("cpu.vcd");
        $dumpvars(0, cpu_tb);
        #12 rst = 0;
        wait (finished);
        @(negedge clk);

        $display("");
        $display("%0d useful instructions + %0d nops in %0d cycles", useful, nops, cycles);
        $display("  CPI (useful instructions only) = %.2f", 1.0 * cycles / useful);
        $display("  CPU time with 200 ps per cycle: %0d x 200 ps = %.1f ns", cycles, cycles * 0.2);
        $display("  for comparison: single-cycle 26.4 ns, multi-cycle 24.4 ns,");
        $display("                  ideal pipeline without nops 37 x 200 ps = 7.4 ns");
        if (x1 == 10 && x3 == 10 && mem4 == 10 && writes == 10 && errors == 0
            && useful == 33 && cycles == 85)
            $display("PASSED: counted to 10, 33 useful instructions in 85 cycles");
        else
            $display("FAILED: x1 = %0d, memory[4] = %0d, %0d writes, %0d instructions, %0d cycles",
                     x1, mem4, writes, useful, cycles);
        $finish;
    end
endmodule
