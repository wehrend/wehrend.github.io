// Hazard detection unit (chapter 34): pure combinational logic in the ID stage.
//
// Load-use hazard: the instruction in EX is a load (lw), and the instruction in ID needs
// its destination register. The loaded value exists only at the end of the MEM stage -
// too late even for forwarding. The only way out is to wait one cycle:
//
//   stall = 1:  - PC and IF/ID keep their values: IF and ID repeat the same instructions
//               - ID/EX gets all control signals 0: a bubble moves on instead of the instruction
//
// One cycle later, the load is in WB and its value comes to the ALU via forwarding (MEM/WB).
module hazard_unit (
    input  wire       id_ex_mem_read,   // instruction in EX is a load?
    input  wire [4:0] id_ex_rd,         // ... and loads into which register?
    input  wire [4:0] if_id_rs1,        // registers read by the instruction in ID
    input  wire [4:0] if_id_rs2,        // (0 if the instruction does not read rs2)
    output wire       stall
);
    assign stall = id_ex_mem_read && (id_ex_rd != 0) &&
                   (id_ex_rd == if_id_rs1 || id_ex_rd == if_id_rs2);
endmodule
