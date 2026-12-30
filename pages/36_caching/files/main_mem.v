// Slow main memory (chapter 36): delivers a whole cache line (4 words = 16 bytes) - but only
// LATENCY clock cycles after it was asked for. This stands for the DRAM, which is many times
// slower than the CPU.
//
// Protocol: the cache sets req = 1 and keeps addr stable until valid = 1 (one cycle).
// The memory has room for 256 words (1 KB). Without a PROGRAM file, every word contains its
// own byte address (word at 0x40 = 0x40) - easy to check in the testbench. With a PROGRAM
// file, the memory is first filled with nop and then loaded (as instr_mem.v before).
module main_mem #(
    parameter LATENCY = 10,
    parameter PROGRAM = ""
) (
    input  wire         clk,
    input  wire         rst,
    input  wire         req,          // the cache asks for a line ...
    input  wire [31:0]  addr,         // ... starting at this address (lower 4 bits are ignored)
    output reg          valid,        // the line is there (for one cycle)
    output reg  [127:0] line          // 4 words: word 0 in bits 31:0, word 3 in bits 127:96
);
    reg [31:0] mem [0:255];

    integer i;
    initial begin
        for (i = 0; i < 256; i = i + 1)
            mem[i] = (PROGRAM == "") ? i * 4 : 32'h00000013;
        if (PROGRAM != "") $readmemh(PROGRAM, mem);
    end

    reg        busy;
    reg [7:0]  count;
    reg [5:0]  line_no;               // which of the 64 lines (addr[9:4])

    always @(posedge clk) begin
        valid <= 1'b0;
        if (rst) begin
            busy <= 1'b0;
        end else if (!busy && req && !valid) begin
            busy    <= 1'b1;          // start: remember the line, count the latency
            count   <= LATENCY - 1;
            line_no <= addr[9:4];
        end else if (busy) begin
            if (count == 0) begin     // done: deliver the whole line at once
                busy  <= 1'b0;
                valid <= 1'b1;
                line  <= {mem[{line_no, 2'd3}], mem[{line_no, 2'd2}],
                          mem[{line_no, 2'd1}], mem[{line_no, 2'd0}]};
            end else
                count <= count - 1;
        end
    end
endmodule
