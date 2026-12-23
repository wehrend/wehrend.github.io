// Control unit of the multi-cycle CPU (chapter 32): a Moore machine (chapter 14).
//
// Every instruction runs through several states, one state per clock cycle:
//
//   FETCH -> DECODE -> EXEC_R  -> WB_ALU                 R-type (add, sub, and, or)   4 cycles
//                   -> EXEC_I  -> WB_ALU                 addi                          4 cycles
//                   -> ADDR    -> MEM_READ -> WB_MEM     lw                            5 cycles
//                   -> ADDR    -> MEM_WRITE              sw                            4 cycles
//                   -> BRANCH                            beq, bne                      3 cycles
//
// The outputs depend only on the state (Moore). Only the next state depends on the opcode.
module control_fsm (
    input  wire       clk,
    input  wire       rst,
    input  wire [6:0] opcode,         // opcode of the instruction in the instruction register IR

    output reg  [3:0] state,          // current state (for testbench and waveform)

    // control signals
    output reg        pc_write,       // PC <= next PC (unconditional)
    output reg        pc_write_cond,  // PC <= branch target, if the branch is taken
    output reg        pc_source,      // 0: ALU result (PC + 4), 1: ALUOut (branch target)
    output reg        ir_write,       // IR <= instruction, OldPC <= PC
    output reg  [1:0] alu_src_a,      // 00: PC, 01: OldPC, 10: register A
    output reg  [1:0] alu_src_b,      // 00: register B, 01: constant 4, 10: immediate
    output reg  [1:0] alu_op,         // 00: add, 01: subtract (compare), 10: from funct3/funct7
    output reg        mem_read,       // data memory: read (result goes into MDR)
    output reg        mem_write,      // data memory: write register B to address ALUOut
    output reg        reg_write,      // register file: write rd
    output reg        mem_to_reg      // 0: write ALUOut, 1: write MDR into rd
);
    // ---- states --------------------------------------------------------------------------
    localparam FETCH     = 4'd0,
               DECODE    = 4'd1,
               EXEC_R    = 4'd2,
               EXEC_I    = 4'd3,
               ADDR      = 4'd4,
               MEM_READ  = 4'd5,
               MEM_WRITE = 4'd6,
               WB_ALU    = 4'd7,
               WB_MEM    = 4'd8,
               BRANCH    = 4'd9;

    // ---- opcodes ---------------------------------------------------------------------------
    localparam OP_R      = 7'b0110011,
               OP_I      = 7'b0010011,
               OP_LW     = 7'b0000011,
               OP_SW     = 7'b0100011,
               OP_BRANCH = 7'b1100011;

    // ---- state register ------------------------------------------------------------------
    reg [3:0] next_state;

    always @(posedge clk)
        if (rst) state <= FETCH;
        else     state <= next_state;

    // ---- next-state logic ------------------------------------------------------------------
    always @(*) begin
        case (state)
            FETCH:     next_state = DECODE;
            DECODE:    case (opcode)
                           OP_R:          next_state = EXEC_R;
                           OP_I:          next_state = EXEC_I;
                           OP_LW, OP_SW:  next_state = ADDR;
                           OP_BRANCH:     next_state = BRANCH;
                           default:       next_state = FETCH;     // unknown instruction: skip it
                       endcase
            EXEC_R:    next_state = WB_ALU;
            EXEC_I:    next_state = WB_ALU;
            ADDR:      next_state = (opcode == OP_LW) ? MEM_READ : MEM_WRITE;
            MEM_READ:  next_state = WB_MEM;
            MEM_WRITE: next_state = FETCH;
            WB_ALU:    next_state = FETCH;
            WB_MEM:    next_state = FETCH;
            BRANCH:    next_state = FETCH;
            default:   next_state = FETCH;
        endcase
    end

    // ---- output logic: control signals per state -----------------------------------------
    always @(*) begin
        // default: nothing happens
        pc_write = 0; pc_write_cond = 0; pc_source = 0; ir_write = 0;
        alu_src_a = 2'b00; alu_src_b = 2'b00; alu_op = 2'b00;
        mem_read = 0; mem_write = 0; reg_write = 0; mem_to_reg = 0;

        case (state)
            FETCH: begin                        // IR <= instruction, PC <= PC + 4
                ir_write  = 1;
                alu_src_a = 2'b00;  alu_src_b = 2'b01;  alu_op = 2'b00;
                pc_write  = 1;      pc_source = 0;
            end
            DECODE: begin                       // A, B <= registers; ALUOut <= OldPC + imm (branch target)
                alu_src_a = 2'b01;  alu_src_b = 2'b10;  alu_op = 2'b00;
            end
            EXEC_R: begin                       // ALUOut <= A op B
                alu_src_a = 2'b10;  alu_src_b = 2'b00;  alu_op = 2'b10;
            end
            EXEC_I: begin                       // ALUOut <= A + imm
                alu_src_a = 2'b10;  alu_src_b = 2'b10;  alu_op = 2'b00;
            end
            ADDR: begin                         // ALUOut <= A + imm (memory address)
                alu_src_a = 2'b10;  alu_src_b = 2'b10;  alu_op = 2'b00;
            end
            MEM_READ: begin                     // MDR <= memory[ALUOut]
                mem_read = 1;
            end
            MEM_WRITE: begin                    // memory[ALUOut] <= B
                mem_write = 1;
            end
            WB_ALU: begin                       // rd <= ALUOut
                reg_write = 1;  mem_to_reg = 0;
            end
            WB_MEM: begin                       // rd <= MDR
                reg_write = 1;  mem_to_reg = 1;
            end
            BRANCH: begin                       // compare A - B; if taken: PC <= ALUOut (target)
                alu_src_a = 2'b10;  alu_src_b = 2'b00;  alu_op = 2'b01;
                pc_write_cond = 1;  pc_source = 1;
            end
        endcase
    end
endmodule
