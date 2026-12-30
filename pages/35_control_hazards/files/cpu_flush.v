// Pipelined RISC-V CPU with flush (chapter 35): the CPU from chapter 34 (forwarding and
// load-use stall), now executing branches CORRECTLY.
//
// Up to chapter 34, the 3 instructions behind a taken branch were always executed - the
// program had to fill these slots with nops. Now the pipeline throws them away:
//
//   flush = the branch in MEM is taken
//     - the PC gets the branch target (as before)
//     - IF/ID, ID/EX and EX/MEM get a bubble: the 3 wrongly fetched instructions disappear
//
// Nothing has been written yet when they are flushed (they have not reached MEM and WB),
// so flushing is safe. The program needs no nops any more - it is plain RISC-V.
// Changes compared to chapter 34 are marked with "FLUSH".
//
// The registers *_pc and *_inst are carried along only so the testbench can show which
// instruction is in which stage.
module cpu #(
    parameter PROGRAM = "program.hex"
) (
    input  wire clk,
    input  wire rst
);
    // =========================================================================
    // IF: instruction fetch
    // =========================================================================
    reg  [31:0] pc;
    wire [31:0] inst;
    wire [31:0] pc_plus4 = pc + 4;

    instr_mem #(.PROGRAM(PROGRAM)) imem (.addr(pc), .inst(inst));

    // the branch decision comes back from the MEM stage (see below)
    wire        pc_src;
    wire        flush = pc_src;                  // FLUSH: taken branch in MEM
    wire [31:0] branch_target_mem;
    wire [31:0] pc_next = pc_src ? branch_target_mem : pc_plus4;

    always @(posedge clk)
        if (rst)         pc <= 0;
        else if (flush)  pc <= branch_target_mem;  // FLUSH: has priority over the stall
        else if (!stall) pc <= pc_next;            // STALL: keep the PC

    // ---- pipeline register IF/ID ---------------------------------------------
    reg [31:0] if_id_pc, if_id_inst;

    always @(posedge clk)
        if (rst || flush) begin                  // FLUSH: bubble instead of the wrong instruction
            if_id_pc   <= 0;
            if_id_inst <= 0;               // 0 = empty stage ("bubble"), every control signal is 0
        end else if (!stall) begin               // STALL: keep the instruction in ID
            if_id_pc   <= pc;
            if_id_inst <= inst;
        end

    // =========================================================================
    // ID: decode and read registers
    // =========================================================================
    wire [6:0] opcode = if_id_inst[6:0];
    wire [4:0] rs1    = if_id_inst[19:15];
    wire [4:0] rs2    = if_id_inst[24:20];

    wire       reg_write, alu_src, mem_to_reg, mem_read, mem_write, branch;
    wire [1:0] alu_op;

    control ctl (
        .opcode(opcode), .reg_write(reg_write), .alu_src(alu_src),
        .mem_to_reg(mem_to_reg), .mem_read(mem_read), .mem_write(mem_write),
        .branch(branch), .alu_op(alu_op)
    );

    wire [31:0] rd1, rd2, imm;

    // rs2 only counts if the instruction really reads it (R-type, sw, branches). For addi and lw
    // these bits are part of the immediate.
    wire uses_rs2 = !alu_src || mem_write;

    // STALL: load-use hazard?
    wire stall;

    hazard_unit hz (
        .id_ex_mem_read(id_ex_mem_read), .id_ex_rd(id_ex_rd),
        .if_id_rs1(rs1), .if_id_rs2(uses_rs2 ? rs2 : 5'd0),
        .stall(stall)
    );

    // the write port is driven by the WB stage: a DIFFERENT, older instruction
    wire        wb_reg_write;
    wire [4:0]  wb_rd;
    wire [31:0] wb_data;

    regfile rf (
        .clk(clk), .rs1(rs1), .rs2(rs2), .rd1(rd1), .rd2(rd2),
        .we(wb_reg_write), .rd(wb_rd), .wd(wb_data)
    );
    imm_gen ig (.inst(if_id_inst), .imm(imm));

    // ---- pipeline register ID/EX ---------------------------------------------
    // control signals for the later stages
    reg        id_ex_reg_write, id_ex_mem_to_reg;                 // for WB
    reg        id_ex_mem_read, id_ex_mem_write, id_ex_branch;     // for MEM
    reg        id_ex_alu_src;  reg [1:0] id_ex_alu_op;            // for EX
    // data
    reg [31:0] id_ex_pc, id_ex_rd1, id_ex_rd2, id_ex_imm, id_ex_inst;
    reg [4:0]  id_ex_rd;
    reg [4:0]  id_ex_rs1, id_ex_rs2;                            // for the forwarding unit
    reg [2:0]  id_ex_funct3;
    reg        id_ex_funct7_5;

    always @(posedge clk)
        if (rst || stall || flush) begin         // STALL or FLUSH: a bubble instead of the instruction
            {id_ex_reg_write, id_ex_mem_to_reg, id_ex_mem_read, id_ex_mem_write,
             id_ex_branch, id_ex_alu_src, id_ex_alu_op} <= 0;
            id_ex_inst <= 0;  id_ex_pc <= 0;
            id_ex_rs1  <= 0;  id_ex_rs2 <= 0;  id_ex_rd <= 0;
        end else begin
            id_ex_reg_write  <= reg_write;
            id_ex_mem_to_reg <= mem_to_reg;
            id_ex_mem_read   <= mem_read;
            id_ex_mem_write  <= mem_write;
            id_ex_branch     <= branch;
            id_ex_alu_src    <= alu_src;
            id_ex_alu_op     <= alu_op;
            id_ex_pc         <= if_id_pc;
            id_ex_rd1        <= rd1;
            id_ex_rd2        <= rd2;
            id_ex_imm        <= imm;
            id_ex_rd         <= if_id_inst[11:7];
            id_ex_rs1        <= rs1;
            id_ex_rs2        <= uses_rs2 ? rs2 : 5'd0;
            id_ex_funct3     <= if_id_inst[14:12];
            id_ex_funct7_5   <= if_id_inst[30];
            id_ex_inst       <= if_id_inst;
        end

    // =========================================================================
    // EX: execute (ALU) and compute the branch target
    // =========================================================================
    // forwarding (00-forwarding) - where is the current value of rs1 and rs2?
    wire [1:0] forward_a, forward_b;

    forwarding_unit fwd (
        .id_ex_rs1(id_ex_rs1), .id_ex_rs2(id_ex_rs2),
        .ex_mem_reg_write(ex_mem_reg_write), .ex_mem_rd(ex_mem_rd),
        .mem_wb_reg_write(mem_wb_reg_write), .mem_wb_rd(mem_wb_rd),
        .forward_a(forward_a), .forward_b(forward_b)
    );

    // one 3-input multiplexer in front of each ALU input
    wire [31:0] fwd_a = (forward_a == 2'b10) ? ex_mem_alu_result :   // from EX/MEM
                        (forward_a == 2'b01) ? wb_data           :   // from MEM/WB
                                               id_ex_rd1;            // from the register file
    wire [31:0] fwd_b = (forward_b == 2'b10) ? ex_mem_alu_result :
                        (forward_b == 2'b01) ? wb_data           :
                                               id_ex_rd2;

    wire [3:0]  alu_ctrl;
    wire [31:0] alu_b = id_ex_alu_src ? id_ex_imm : fwd_b;
    wire [31:0] alu_result;
    wire        zero, overflow;

    alu_control actl (.alu_op(id_ex_alu_op), .funct7_5(id_ex_funct7_5),
                      .funct3(id_ex_funct3), .alu_ctrl(alu_ctrl));

    alu #(.N(32)) alu (
        .a(fwd_a), .b(alu_b), .ctrl(alu_ctrl),
        .result(alu_result), .zero(zero), .overflow(overflow)
    );

    wire [31:0] branch_target = id_ex_pc + id_ex_imm;
    wire        branch_taken  = zero ^ id_ex_funct3[0];          // funct3[0] = 1 for bne

    // ---- pipeline register EX/MEM --------------------------------------------
    reg        ex_mem_reg_write, ex_mem_mem_to_reg;
    reg        ex_mem_mem_read, ex_mem_mem_write, ex_mem_branch;
    reg [31:0] ex_mem_branch_target, ex_mem_alu_result, ex_mem_rd2, ex_mem_pc, ex_mem_inst;
    reg        ex_mem_taken;
    reg [4:0]  ex_mem_rd;

    always @(posedge clk)
        if (rst || flush) begin                  // FLUSH: bubble instead of the wrong instruction
            {ex_mem_reg_write, ex_mem_mem_to_reg, ex_mem_mem_read,
             ex_mem_mem_write, ex_mem_branch} <= 0;
            ex_mem_inst <= 0; ex_mem_pc <= 0;
        end else begin
            ex_mem_reg_write     <= id_ex_reg_write;
            ex_mem_mem_to_reg    <= id_ex_mem_to_reg;
            ex_mem_mem_read      <= id_ex_mem_read;
            ex_mem_mem_write     <= id_ex_mem_write;
            ex_mem_branch        <= id_ex_branch;
            ex_mem_branch_target <= branch_target;
            ex_mem_taken         <= branch_taken;
            ex_mem_alu_result    <= alu_result;
            ex_mem_rd2           <= fwd_b;          // the value sw stores, forwarded as well
            ex_mem_rd            <= id_ex_rd;
            ex_mem_pc            <= id_ex_pc;
            ex_mem_inst          <= id_ex_inst;
        end

    // =========================================================================
    // MEM: data memory access and branch decision
    // =========================================================================
    wire [31:0] mem_data;

    data_mem dmem (
        .clk(clk), .addr(ex_mem_alu_result), .mem_read(ex_mem_mem_read),
        .mem_write(ex_mem_mem_write), .wd(ex_mem_rd2), .rd(mem_data)
    );

    // back to the PC: by now, 3 more instructions have been fetched behind the branch -
    // if the branch is taken, FLUSH turns them into bubbles (see above)
    assign pc_src            = ex_mem_branch & ex_mem_taken;
    assign branch_target_mem = ex_mem_branch_target;

    // ---- pipeline register MEM/WB --------------------------------------------
    reg        mem_wb_reg_write, mem_wb_mem_to_reg;
    reg [31:0] mem_wb_mem_data, mem_wb_alu_result, mem_wb_pc, mem_wb_inst;
    reg [4:0]  mem_wb_rd;

    always @(posedge clk)
        if (rst) begin
            {mem_wb_reg_write, mem_wb_mem_to_reg} <= 0;
            mem_wb_inst <= 0; mem_wb_pc <= 0;
        end else begin
            mem_wb_reg_write  <= ex_mem_reg_write;
            mem_wb_mem_to_reg <= ex_mem_mem_to_reg;
            mem_wb_mem_data   <= mem_data;
            mem_wb_alu_result <= ex_mem_alu_result;
            mem_wb_rd         <= ex_mem_rd;
            mem_wb_pc         <= ex_mem_pc;
            mem_wb_inst       <= ex_mem_inst;
        end

    // =========================================================================
    // WB: write back (into the register file in the ID stage, see above)
    // =========================================================================
    assign wb_reg_write = mem_wb_reg_write;
    assign wb_rd        = mem_wb_rd;
    assign wb_data      = mem_wb_mem_to_reg ? mem_wb_mem_data : mem_wb_alu_result;
endmodule
