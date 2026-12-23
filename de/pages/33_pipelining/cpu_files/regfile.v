// Register file for the pipeline (chapter 33): the same as in chapter 26, with one change.
//
// In the pipeline, one instruction writes its result in the WB stage while, in the same
// clock cycle, a later instruction reads its operands in the ID stage. If both use the same
// register, the reader would still get the OLD value: the write happens only at the end
// of the cycle. Textbooks solve this with "write in the first half of the cycle, read in
// the second half". Here we do the same thing without a second clock edge (see chapter 27,
// why the negative edge is a bad idea on the FPGA): if a register is being written right
// now, the read port passes the new value straight through ("write-through").
module regfile (
    input  wire        clk,
    input  wire [4:0]  rs1,         // read port 1
    input  wire [4:0]  rs2,         // read port 2
    output wire [31:0] rd1,
    output wire [31:0] rd2,
    input  wire        we,          // RegWrite (from the WB stage)
    input  wire [4:0]  rd,          // write port
    input  wire [31:0] wd
);
    reg [31:0] regs [0:31];

    // simulation start: all registers 0 (otherwise "x" = unknown, see hazard_tb.v)
    integer i;
    initial for (i = 0; i < 32; i = i + 1) regs[i] = 0;

    wire write_rs1 = we && (rd != 0) && (rd == rs1);   // NEW: is rs1 being written right now?
    wire write_rs2 = we && (rd != 0) && (rd == rs2);

    assign rd1 = (rs1 == 0) ? 32'd0 : write_rs1 ? wd : regs[rs1];
    assign rd2 = (rs2 == 0) ? 32'd0 : write_rs2 ? wd : regs[rs2];

    always @(posedge clk)
        if (we && rd != 0)
            regs[rd] <= wd;
endmodule
