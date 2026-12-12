// Only full frames count towards the unattended display limit.
module exposure(
    input clk,
    input reset,
    input boundary,
    input publish,
    input [7:0] draft_dwell,
    input [15:0] draft_limit,
    input control,
    input [1:0] action,
    output reg applied,
    output reg [7:0] dwell,
    output reg [15:0] limit,
    output reg [15:0] age,
    output reg [31:0] frames,
    output reg [31:0] lit_frames,
    output reg manual,
    output reg expired,
    output reg has_page,
    output reg trip,
    output enabled
);
    localparam KEEP=0, BLACK=1, RESUME=2;
    reg waiting;
    reg [1:0] intent;
    wire [1:0] selected = control ? action : intent;
    wire execute = waiting || control;
    assign enabled = has_page && !expired && !manual;
    always @(posedge clk) begin
        if (reset) begin
            dwell <= 16;
            limit <= 0;
            age <= 0;
            frames <= 0;
            lit_frames <= 0;
            manual <= 0;
            expired <= 0;
            has_page <= 0;
            trip <= 0;
            applied <= 0;
            intent <= 0;
            waiting <= 0;
        end else begin
            trip <= 0;
            applied <= 0;
            if (control) begin
                intent <= action;
                waiting <= 1;
            end
            if (boundary) begin
                frames <= frames + 1'b1;
                if (enabled)
                    lit_frames <= lit_frames + 1'b1;
                if (publish) begin
                    dwell <= draft_dwell;
                    limit <= draft_limit;
                    age <= 0;
                    has_page <= 1;
                    expired <= 0;
                end else if (execute) begin
                    waiting <= 0;
                    applied <= 1;
                    case (selected)
                        KEEP: begin
                            age <= 0;
                            expired <= 0;
                        end
                        BLACK: manual <= 1;
                        RESUME: begin
                            manual <= 0;
                            expired <= 0;
                            age <= 0;
                        end
                        default: manual <= manual;
                    endcase
                end else if (enabled) begin
                    if (age != 16'hffff)
                        age <= age + 1'b1;
                    if (limit != 0 && age >= limit-1'b1) begin
                        expired <= 1;
                        trip <= 1;
                    end
                end
            end
        end
    end
endmodule
