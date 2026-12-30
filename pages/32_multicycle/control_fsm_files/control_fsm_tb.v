`timescale 1ns / 1ps

// Testbench for the control FSM: for every instruction type, the sequence of states is checked.
module control_fsm_tb;
    reg        clk = 0, rst = 1;
    reg  [6:0] opcode = 7'b0;
    wire [3:0] state;
    wire pc_write, pc_write_cond, pc_source, ir_write, mem_read, mem_write, reg_write, mem_to_reg;
    wire [1:0] alu_src_a, alu_src_b, alu_op;

    always #5 clk = ~clk;

    control_fsm dut (
        .clk(clk), .rst(rst), .opcode(opcode), .state(state),
        .pc_write(pc_write), .pc_write_cond(pc_write_cond), .pc_source(pc_source), .ir_write(ir_write),
        .alu_src_a(alu_src_a), .alu_src_b(alu_src_b), .alu_op(alu_op),
        .mem_read(mem_read), .mem_write(mem_write), .reg_write(reg_write), .mem_to_reg(mem_to_reg)
    );

    // state names for the output
    function [8*9-1:0] name(input [3:0] s);
        case (s)
            0: name = "FETCH";    1: name = "DECODE";   2: name = "EXEC_R";
            3: name = "EXEC_I";   4: name = "ADDR";     5: name = "MEM_READ";
            6: name = "MEM_WRITE";7: name = "WB_ALU";   8: name = "WB_MEM";
            9: name = "BRANCH";   default: name = "?";
        endcase
    endfunction

    integer errors = 0;

    // runs one instruction from FETCH until the next FETCH, prints the states, checks the number of cycles
    task run(input [6:0] op, input [8*6-1:0] label, input integer expected_cycles);
        integer cycles;
        begin
            opcode = op;
            cycles = 0;
            $write("%-6s:", label);
            $write(" %0s", name(state));        // first state: FETCH
            @(negedge clk); cycles = 1;
            while (state != 0) begin            // until we are back in FETCH
                $write(" -> %0s", name(state));
                @(negedge clk); cycles = cycles + 1;
            end
            $display("   (%0d cycles)", cycles);
            if (cycles != expected_cycles) begin
                $display("  ERROR: expected %0d cycles", expected_cycles);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        @(negedge clk); rst = 0;                // now in FETCH
        run(7'b0110011, "R-type", 4);
        run(7'b0010011, "addi",   4);
        run(7'b0000011, "lw",     5);
        run(7'b0100011, "sw",     4);
        run(7'b1100011, "branch", 3);
        if (errors == 0) $display("PASSED");
        else             $display("FAILED: %0d errors", errors);
        $finish;
    end
endmodule
