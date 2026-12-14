// Direct-mapped cache for reading (chapter 36): 8 lines of 4 words (16 bytes) = 128 bytes.
//
// The 32-bit address is split into three fields:
//
//    31                     7 6     4 3    2 1  0
//   +------------------------+-------+------+----+
//   |          tag           | index | word | 00 |
//   +------------------------+-------+------+----+
//          25 bits             3 bits 2 bits
//
//   index: which of the 8 lines      word: which word inside the line
//   tag:   which of all the memory blocks with this index is stored in the line right now
//
// Hit:  the line is valid and its tag matches -> the word is delivered in the same cycle.
// Miss: the whole line is fetched from the slow main memory (FILL). As soon as it arrives,
//       the requested word is passed through directly and the line is stored.
//
// Writes are not supported here - this cache is meant for instructions (chapter text:
// write-through and write-back).
//
// ENABLE = 0 turns the cache off: nothing is stored, every access goes to main memory.
// Useful for comparison.
module cache #(
    parameter ENABLE = 1
) (
    input  wire         clk,
    input  wire         rst,
    // CPU side
    input  wire [31:0]  addr,
    input  wire         req,          // the CPU wants to read addr
    output wire [31:0]  data,
    output wire         ready,        // data is valid in this cycle (otherwise: wait)
    output wire         hit,          // ... and it came from the cache
    // memory side
    output wire         mem_req,
    output wire [31:0]  mem_addr,
    input  wire         mem_valid,
    input  wire [127:0] mem_line
);
    reg         valid [0:7];
    reg [24:0]  tags  [0:7];
    reg [127:0] lines [0:7];

    wire [24:0] tag   = addr[31:7];
    wire [2:0]  index = addr[6:4];
    wire [1:0]  word  = addr[3:2];

    // ---- hit: valid AND tag matches (the comparator from the figure) --------
    assign hit = req && valid[index] && (tags[index] == tag);

    // ---- fill: fetch a missing line from main memory ------------------------
    reg         filling;
    reg [31:0]  fill_addr;            // the line being fetched (the CPU may change addr meanwhile)

    assign mem_req  = filling;
    assign mem_addr = {fill_addr[31:4], 4'b0000};

    // the line just arriving from main memory contains the requested word?
    wire arriving = filling && mem_valid && (fill_addr[31:4] == addr[31:4]);

    assign ready = hit || (req && arriving);

    // one word out of a line of 4
    function [31:0] pick(input [127:0] l, input [1:0] w);
        pick = l[w*32 +: 32];
    endfunction

    assign data = hit ? pick(lines[index], word) : pick(mem_line, word);

    integer k;
    always @(posedge clk)
        if (rst) begin
            filling <= 1'b0;
            for (k = 0; k < 8; k = k + 1) valid[k] <= 1'b0;
        end else if (filling) begin
            if (mem_valid) begin                       // the line has arrived: store it
                filling <= 1'b0;
                if (ENABLE) begin
                    valid[fill_addr[6:4]] <= 1'b1;
                    tags [fill_addr[6:4]] <= fill_addr[31:7];
                    lines[fill_addr[6:4]] <= mem_line;
                end
            end
        end else if (req && !hit) begin               // miss: start fetching the line
            filling   <= 1'b1;
            fill_addr <= addr;
        end
endmodule
