// Instruction memory: 64 words, read-only, loaded from a hex file at simulation start.
// Change for the pipeline (chapter 33): all words are first filled with "nop"
// (addi x0, x0, 0 = 0x00000013). The pipeline fetches up to 3 instructions beyond a branch
// before it knows whether the branch is taken; these must be harmless, not undefined (x).
module instr_mem #(
    parameter PROGRAM = "program.hex"
) (
    input  wire [31:0] addr,
    output wire [31:0] inst
);
    reg [31:0] mem [0:63];

    integer i;
    initial begin
        for (i = 0; i < 64; i = i + 1) mem[i] = 32'h00000013;   // nop
        $readmemh(PROGRAM, mem);
    end

    assign inst = mem[addr[7:2]];
endmodule
