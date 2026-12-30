// Forwarding unit (chapter 34): pure combinational logic in the EX stage.
//
// The instruction in EX needs the registers rs1 and rs2. If one of the two older
// instructions in front of it (in MEM or in WB) writes exactly that register, the register
// file still holds the OLD value - but the new one already exists in a pipeline register.
// The forwarding unit finds out where, and sets the multiplexers in front of the ALU:
//
//   forward = 00: value from the register file (ID/EX), no hazard
//   forward = 10: value from EX/MEM  (result of the instruction directly before)
//   forward = 01: value from MEM/WB  (result of the instruction two before, or a loaded value)
//
// Three instructions before is already handled by the write-through of the register file.
module forwarding_unit (
    input  wire [4:0] id_ex_rs1,          // registers read by the instruction in EX
    input  wire [4:0] id_ex_rs2,
    input  wire       ex_mem_reg_write,   // instruction in MEM: writes a register? which one?
    input  wire [4:0] ex_mem_rd,
    input  wire       mem_wb_reg_write,   // instruction in WB: writes a register? which one?
    input  wire [4:0] mem_wb_rd,
    output reg  [1:0] forward_a,          // multiplexer in front of ALU input A (rs1)
    output reg  [1:0] forward_b           // multiplexer in front of ALU input B and store data (rs2)
);
    // x0 is always 0, even if an instruction "writes" it: never forward to x0
    wire mem_writes = ex_mem_reg_write && (ex_mem_rd != 0);
    wire wb_writes  = mem_wb_reg_write && (mem_wb_rd != 0);

    // The order matters: if BOTH older instructions write the same register,
    // the newer one (in MEM) wins - its value is the current one.
    always @(*) begin
        if      (mem_writes && ex_mem_rd == id_ex_rs1) forward_a = 2'b10;
        else if (wb_writes  && mem_wb_rd == id_ex_rs1) forward_a = 2'b01;
        else                                           forward_a = 2'b00;

        if      (mem_writes && ex_mem_rd == id_ex_rs2) forward_b = 2'b10;
        else if (wb_writes  && mem_wb_rd == id_ex_rs2) forward_b = 2'b01;
        else                                           forward_b = 2'b00;
    end
endmodule
