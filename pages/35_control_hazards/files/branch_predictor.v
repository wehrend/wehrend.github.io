// Dynamic branch predictor (chapter 35): branch history table (BHT) with 2-bit counters
// plus branch target buffer (BTB), 16 entries each, indexed by PC bits [5:2].
//
// Lookup (IF stage, combinational): is the instruction at this PC a known branch, and was
// it taken often enough recently? Then predict "taken" and deliver the target address -
// IF can fetch from there in the very next cycle.
//
// Update (EX stage, at the clock edge): when a branch is decided, its counter moves one
// step towards what really happened, and its target is stored.
//
// The 2-bit counter is a small Moore automaton (chapter 14):
//
//   00 strongly not taken <-> 01 weakly not taken <-> 10 weakly taken <-> 11 strongly taken
//      (taken: one step to the right, not taken: one step to the left, saturating at both ends)
//
//   prediction = upper bit: 1x = "taken". It takes TWO wrong guesses in a row to change it.
module branch_predictor (
    input  wire        clk,
    input  wire        rst,
    // lookup in IF
    input  wire [31:0] pc,
    output wire        predict_taken,
    output wire [31:0] predict_target,
    // update from EX
    input  wire        update,           // a branch is in EX
    input  wire [31:0] update_pc,        // its address
    input  wire        taken,            // what really happened
    input  wire [31:0] target            // its branch target
);
    reg [1:0]  counter [0:15];           // BHT: one 2-bit counter per entry
    reg        valid   [0:15];           // BTB: entry used?
    reg [31:0] tag     [0:15];           // BTB: full address of the branch (no aliasing)
    reg [31:0] dest    [0:15];           // BTB: branch target

    wire [3:0] i = pc[5:2];
    wire [3:0] u = update_pc[5:2];

    // a branch the BTB does not know is predicted "not taken" (as before)
    assign predict_taken  = valid[i] && (tag[i] == pc) && counter[i][1];
    assign predict_target = dest[i];

    integer k;
    always @(posedge clk)
        if (rst) begin
            for (k = 0; k < 16; k = k + 1) begin
                counter[k] <= 2'b01;     // start: weakly not taken
                valid[k]   <= 1'b0;
            end
        end else if (update) begin
            if (taken  && counter[u] != 2'b11) counter[u] <= counter[u] + 1;
            if (!taken && counter[u] != 2'b00) counter[u] <= counter[u] - 1;
            valid[u] <= 1'b1;
            tag[u]   <= update_pc;
            dest[u]  <= target;
        end
endmodule
