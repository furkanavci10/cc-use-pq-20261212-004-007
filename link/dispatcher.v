// Stop-and-wait service. The last successful exchange is immutable on retry.
module dispatcher(
    input clk,
    input reset,
    input pending,
    input [55:0] request,
    output take,
    input idle,
    output offer,
    output reg [55:0] reply,
    output reg issue,
    output [7:0] op,
    output [7:0] arg,
    output [31:0] data,
    input done,
    input [7:0] status,
    input [31:0] result,
    input [15:0] edition,
    input [7:0] dirty,
    input editing,
    input [7:0] dwell,
    input [15:0] limit,
    input [15:0] age,
    input [31:0] frames,
    input [31:0] lit_frames,
    input manual,
    input expired,
    input enabled,
    input has_page,
    output reg control,
    output reg [1:0] action,
    input applied,
    input alarm,
    input [31:0] snapshot,
    output reg clear,
    output reg replay,
    output reg conflict,
    output reg sample,
    input sampled,
    input available,
    input [31:0] readout,
    output reg refused
);
    localparam LISTEN=0, DECODE=1, PAGE=2, DISPLAY=3,
               RECORD=4, OFFER=5, SENT=6, MEASURE=7;
    localparam OK=0, COLLISION=1, INVALID=2, UNKNOWN=7;
    reg [2:0] state;
    reg [55:0] current;
    reg [55:0] saved_request;
    reg [55:0] saved_reply;
    reg saved;
    reg [7:0] code;
    reg [31:0] answer;
    wire [7:0] seq_no = current[55:48];
    wire [7:0] flags = {2'b0,alarm,has_page,expired,manual,enabled,editing};
    wire [55:0] response = {seq_no,code,flags,answer};
    assign take = state == LISTEN && pending && idle;
    assign offer = state == OFFER;
    assign op = current[47:40];
    assign arg = current[39:32];
    assign data = current[31:0];

    task query;
        input [7:0] selector;
        begin
            case (selector)
                0: answer <= {edition,dirty,dwell};
                1: answer <= {limit,age};
                2: answer <= frames;
                3: answer <= lit_frames;
                4: answer <= 32'h01100802;
                default: code <= INVALID;
            endcase
        end
    endtask
    always @(posedge clk) begin
        if (reset) begin
            state <= LISTEN;
            current <= 0;
            sample <= 0;
            reply <= 0;
            saved_request <= 0;
            saved_reply <= 0;
            saved <= 0;
            issue <= 0;
            control <= 0;
            action <= 0;
            clear <= 0;
            replay <= 0;
            conflict <= 0;
            refused <= 0;
            answer <= 0;
            code <= OK;
        end else begin
            issue <= 0;
            control <= 0;
            clear <= 0;
            replay <= 0;
            conflict <= 0;
            refused <= 0;
            sample <= 0;
            case (state)
                LISTEN: if (take) begin
                    current <= request;
                    answer <= 0;
                    code <= OK;
                    state <= DECODE;
                end
                DECODE: begin
                    state <= RECORD;
                    if (saved && seq_no == saved_request[55:48]) begin
                        if (current == saved_request) begin
                            reply <= saved_reply;
                            replay <= 1;
                            state <= OFFER;
                        end else begin
                            code <= COLLISION;
                            conflict <= 1;
                        end
                    end else if (op >= 8'h10 && op <= 8'h1b) begin
                        issue <= 1;
                        state <= PAGE;
                    end else if (data != 0)
                        code <= INVALID;
                    else case (op)
                        8'h01: query(arg);
                        8'h02: begin
                            if (arg > 2)
                                code <= INVALID;
                            else begin
                                action <= arg[1:0];
                                control <= 1;
                                state <= DISPLAY;
                            end
                        end
                        8'h03: begin
                            if (arg > 2)
                                code <= INVALID;
                            else
                                answer <= snapshot;
                        end
                        8'h04: begin
                            if (arg != 0)
                                code <= INVALID;
                            else
                                clear <= 1;
                        end
                        8'h05: begin
                            if (arg == 0) begin
                                sample <= 1;
                                state <= MEASURE;
                            end else if (arg > 7)
                                code <= INVALID;
                            else if (!available)
                                code <= 8;
                            else
                                answer <= readout;
                        end
                        default: code <= UNKNOWN;
                    endcase
                end
                PAGE: if (done) begin
                    code <= status;
                    answer <= result;
                    state <= RECORD;
                end
                DISPLAY: if (applied) begin
                    answer <= frames;
                    state <= RECORD;
                end
                MEASURE: if (sampled) begin
                    answer <= readout;
                    state <= RECORD;
                end
                RECORD: begin
                    reply <= response;
                    if (code == OK) begin
                        saved <= 1;
                        saved_request <= current;
                        saved_reply <= response;
                    end else if (code != COLLISION)
                        refused <= 1;
                    state <= OFFER;
                end
                OFFER: if (idle)
                    state <= SENT;
                SENT: if (idle)
                    state <= LISTEN;
                default: state <= LISTEN;
            endcase
        end
    end
endmodule
