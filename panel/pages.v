module cue_pages(
    input clk,
    input reset,
    input issue,
    input [7:0] op,
    input [7:0] arg,
    input [31:0] data,
    input boundary,
    input [2:0] scan_row,
    output [31:0] scan_word,
    output reg editing,
    output reg [15:0] edition,
    output reg [7:0] dirty,
    output reg done,
    output reg [7:0] status,
    output reg [31:0] result,
    output publish,
    output reg [7:0] draft_dwell,
    output reg [15:0] draft_limit,
    input [7:0] live_dwell,
    input [15:0] live_limit
);
    localparam FREE=0, OPEN=1, PAINT=2, MOVE=3, COPY=4,
               HASH_LOAD=5, HASH_BIT=6, REVIEW=7, WAIT_FRAME=8,
               FINISH=9, TRANSFER=10, PROOF=11;
    localparam OK=0, INVALID=2, NO_DRAFT=3, ALREADY_OPEN=4,
               MISMATCH=5, STALE=6;
    reg [3:0] state;
    reg [31:0] pages[0:15];
    reg front;
    reg [2:0] cursor;
    reg [2:0] stop_row;
    reg [2:0] source;
    reg backwards;
    reg [15:0] digest;
    reg [31:0] shift;
    reg [4:0] bit_index;
    reg [7:0] changed;
    wire [3:0] live_addr = {front,cursor};
    wire [3:0] edit_addr = {~front,cursor};
    wire [31:0] original = pages[live_addr];
    wire [31:0] candidate = pages[edit_addr];
    wire [31:0] painted;
    wire [31:0] moved;
    wire [2:0] first_row = arg[2:0];
    wire [2:0] last_row = arg[6:4];
    wire range_ok = !arg[7] && !arg[3] && first_row <= last_row;
    wire [3:0] span = last_row - first_row;
    wire [3:0] dest_end = {1'b0,data[2:0]} + span;
    wire [7:0] row_bit = 8'b1 << cursor;
    wire hash_feedback = shift[31] ^ digest[15];
    wire hash_draft = op == 8'h17 || arg[0];
    assign scan_word = pages[{front,scan_row}];
    assign publish = state == WAIT_FRAME && boundary;
    reg proof_start;
    wire [2:0] proof_addr;
    wire proof_ready;
    wire [31:0] proof_report;
    proof footprint(
        .clk(clk), .reset(reset), .start(proof_start),
        .top_row(first_row), .bottom_row(last_row),
        .left(data[3:0]), .right(data[7:4]), .threshold(data[9:8]),
        .address(proof_addr), .word(pages[{~front,proof_addr}]),
        .ready(proof_ready), .report(proof_report)
    );
    brush color(
        .base(candidate), .mask(data[15:0]), .ink(data[17:16]),
        .mode(data[20:18]), .painted(painted)
    );
    typeset spacing(
        .base(candidate), .first(data[3:0]), .last(data[7:4]),
        .mode(data[9:8]), .background(data[11:10]), .moved(moved)
    );

    // A complete row write always records *difference*, not edit history.
    task write_row;
        input [31:0] word;
        begin
            pages[edit_addr] <= word;
            if (word == original)
                dirty <= dirty & ~row_bit;
            else
                dirty <= dirty | row_bit;
            if (word != candidate)
                changed <= changed | row_bit;
        end
    endtask

    task reject;
        input [7:0] why;
        begin
            status <= why;
            state <= FINISH;
        end
    endtask

    integer i;
    always @(posedge clk) begin
        if (reset) begin
            for (i=0;i<16;i=i+1)
                pages[i] <= 0;
            state <= FREE;
            front <= 0;
            proof_start <= 0;
            editing <= 0;
            edition <= 0;
            dirty <= 0;
            done <= 0;
            result <= 0;
            status <= OK;
            draft_dwell <= 16;
            draft_limit <= 0;
            cursor <= 0;
            stop_row <= 0;
            changed <= 0;
            digest <= 0;
            shift <= 0;
            bit_index <= 0;
            source <= 0;
            backwards <= 0;
        end else begin
            done <= 0;
            proof_start <= 0;
            case (state)
                FREE: if (issue) begin
                    status <= OK;
                    result <= 0;
                    cursor <= first_row;
                    stop_row <= last_row;
                    changed <= 0;
                    state <= FINISH;
                    if (!editing && op != 8'h10 && op != 8'h18 && op != 8'h1a)
                        reject(NO_DRAFT);
                    else case (op)
                        8'h10: begin
                            if (editing)
                                reject(ALREADY_OPEN);
                            else if (arg > 1 || data[31:16] != 0)
                                reject(INVALID);
                            else if (data[15:0] != edition) begin
                                result <= {16'b0,edition};
                                reject(STALE);
                            end else begin
                                cursor <= 0;
                                dirty <= 0;
                                draft_dwell <= live_dwell;
                                draft_limit <= live_limit;
                                state <= OPEN;
                            end
                        end
                        8'h11: begin
                            if (arg > 7)
                                reject(INVALID);
                            else
                                state <= COPY;
                        end
                        8'h12: begin
                            if (!range_ok || data[31:21] != 0 || data[20:18] > 5)
                                reject(INVALID);
                            else
                                state <= PAINT;
                        end
                        8'h13: begin
                            if (!range_ok || data[31:12] != 0 || data[3:0] > data[7:4])
                                reject(INVALID);
                            else
                                state <= MOVE;
                        end
                        8'h14: begin
                            if (!range_ok || data > 7 || dest_end > 7)
                                reject(INVALID);
                            else begin
                                backwards <= data[2:0] > first_row;
                                if (data[2:0] > first_row) begin
                                    cursor <= dest_end[2:0];
                                    source <= last_row;
                                    stop_row <= data[2:0];
                                end else begin
                                    cursor <= data[2:0];
                                    source <= first_row;
                                    stop_row <= dest_end[2:0];
                                end
                                state <= TRANSFER;
                            end
                        end
                        8'h15: begin
                            if (arg != 0 || data[31:24] != 0 || data[7:0] == 0)
                                reject(INVALID);
                            else begin
                                draft_dwell <= data[7:0];
                                draft_limit <= data[23:8];
                                result <= data;
                            end
                        end
                        8'h16: begin
                            if (arg != 0 || data != 0)
                                reject(INVALID);
                            else begin
                                editing <= 0;
                                dirty <= 0;
                            end
                        end
                        8'h17, 8'h1a: begin
                            if (arg > 1 || data[31:16] != 0 ||
                                ((op == 8'h1a || !arg[0]) && data != 0))
                                reject(INVALID);
                            else if (hash_draft && !editing)
                                reject(NO_DRAFT);
                            else begin
                                digest <= 16'hffff;
                                cursor <= 0;
                                state <= HASH_LOAD;
                            end
                        end
                        8'h18: begin
                            if (arg[6:3] != 0 || data != 0)
                                reject(INVALID);
                            else if (arg[7] && !editing)
                                reject(NO_DRAFT);
                            else
                                result <= pages[{front ^ arg[7],first_row}];
                        end
                        8'h19: begin
                            if (arg > 7 || data != 0)
                                reject(INVALID);
                            else
                                state <= COPY;
                        end
                        8'h1b: begin
                            if (!range_ok || data[31:10] != 0 ||
                                data[7:4] < data[3:0] || data[9:8] == 0)
                                reject(INVALID);
                            else begin
                                proof_start <= 1;
                                state <= PROOF;
                            end
                        end
                        default: reject(INVALID);
                    endcase
                end
                PROOF: if (proof_ready) begin
                    result <= proof_report;
                    state <= FINISH;
                end
                OPEN: begin
                    pages[edit_addr] <= arg[0] ? original : 0;
                    if (!arg[0] && original != 0)
                        dirty <= dirty | row_bit;
                    cursor <= cursor + 1'b1;
                    if (cursor == 7) begin
                        editing <= 1;
                        state <= FINISH;
                    end
                end
                COPY: begin
                    write_row(op == 8'h19 ? original : data);
                    state <= FINISH;
                end
                PAINT, MOVE: begin
                    write_row(state == PAINT ? painted : moved);
                    cursor <= cursor + 1'b1;
                    if (cursor == stop_row)
                        state <= FINISH;
                end
                TRANSFER: begin
                    write_row(pages[{~front,source}]);
                    if (backwards) begin
                        cursor <= cursor - 1'b1;
                        source <= source - 1'b1;
                    end else begin
                        cursor <= cursor + 1'b1;
                        source <= source + 1'b1;
                    end
                    if (cursor == stop_row)
                        state <= FINISH;
                end
                HASH_LOAD: begin
                    shift <= hash_draft ? candidate : original;
                    bit_index <= 0;
                    state <= HASH_BIT;
                end
                HASH_BIT: begin
                    shift <= shift << 1;
                    digest <= (digest << 1) ^ (hash_feedback ? 16'h1021 : 0);
                    bit_index <= bit_index + 1'b1;
                    if (bit_index == 31) begin
                        cursor <= cursor + 1'b1;
                        state <= cursor == 7 ? REVIEW : HASH_LOAD;
                    end
                end
                REVIEW: begin
                    result <= {edition,digest};
                    if (op == 8'h1a)
                        state <= FINISH;
                    else if (arg[0] && digest != data[15:0])
                        reject(MISMATCH);
                    else
                        state <= WAIT_FRAME;
                end
                WAIT_FRAME: if (boundary) begin
                    front <= ~front;
                    edition <= edition + 1'b1;
                    result <= {edition + 1'b1,digest};
                    dirty <= 0;
                    editing <= 0;
                    state <= FINISH;
                end
                FINISH: begin
                    if (status == OK && ((op >= 8'h10 && op <= 8'h14) || op == 8'h19))
                        result <= {edition,changed,dirty};
                    done <= 1;
                    state <= FREE;
                end
                default: state <= FREE;
            endcase
        end
    end
endmodule
