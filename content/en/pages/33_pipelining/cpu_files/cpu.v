// Pipelined RISC-V CPU (chapter 33): the single-cycle data path from chapter 26,
// cut into 5 stages by 4 pipeline registers.
//
//    IF  --IF/ID-->  ID  --ID/EX-->  EX  --EX/MEM-->  MEM  --MEM/WB-->  WB
//   fetch          decode,         ALU,             data memory,      write back
//                  read registers  branch target    branch decision
//
// Every stage works on a different instruction in the same clock cycle. At every rising
// edge, each instruction moves one stage further, together with everything it still needs
// later: its control signals, its operands, its destination register.
//
// This pipeline has NO hazard handling: it does not notice when an instruction needs a
// result that is not written yet (data hazard, chapter 34), and it does not stop the
// instructions behind a taken branch (control hazard, chapter 35). The program has to take
// care of that itself (program_nops.hex).
//
// The registers *_pc and *_inst are carried along only so the testbench can show which
// instruction is in which stage. The CPU itself does not need them after ID (except the
// PC for the branch target in EX).
module cpu #(
    parameter PROGRAM = "program_nops.hex"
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
    wire [31:0] branch_target_mem;
    wire [31:0] pc_next = pc_src ? branch_target_mem : pc_plus4;

    always @(posedge clk)
        if (rst) pc <= 0;
        else     pc <= pc_next;

    // ---- pipeline register IF/ID ---------------------------------------------
    reg [31:0] if_id_pc, if_id_inst;

    always @(posedge clk)
        if (rst) begin
            if_id_pc   <= 0;
            if_id_inst <= 0;               // 0 = empty stage ("bubble"), every control signal is 0
        end else begin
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
    reg [2:0]  id_ex_funct3;
    reg        id_ex_funct7_5;

    always @(posedge clk)
        if (rst) begin
            {id_ex_reg_write, id_ex_mem_to_reg, id_ex_mem_read, id_ex_mem_write,
             id_ex_branch, id_ex_alu_src, id_ex_alu_op} <= 0;
            id_ex_inst <= 0;  id_ex_pc <= 0;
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
            id_ex_funct3     <= if_id_inst[14:12];
            id_ex_funct7_5   <= if_id_inst[30];
            id_ex_inst       <= if_id_inst;
        end

    // =========================================================================
    // EX: execute (ALU) and compute the branch target
    // =========================================================================
    wire [3:0]  alu_ctrl;
    wire [31:0] alu_b = id_ex_alu_src ? id_ex_imm : id_ex_rd2;
    wire [31:0] alu_result;
    wire        zero, overflow;

    alu_control actl (.alu_op(id_ex_alu_op), .funct7_5(id_ex_funct7_5),
                      .funct3(id_ex_funct3), .alu_ctrl(alu_ctrl));

    alu #(.N(32)) alu (
        .a(id_ex_rd1), .b(alu_b), .ctrl(alu_ctrl),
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
        if (rst) begin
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
            ex_mem_rd2           <= id_ex_rd2;      // the value sw stores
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

    // back to the PC: by now, 3 more instructions have been fetched behind the branch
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
