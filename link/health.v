// Saturating event counters. A clear concurrent with a fault keeps that event.
module link_health(
    input clk,
    input reset,
    input clear,
    input framing,
    input break_seen,
    input crc_bad,
    input expired,
    input overrun,
    input replay,
    input conflict,
    input refused,
    input trip,
    input published,
    input received,
    input [1:0] group,
    output reg [31:0] snapshot,
    output alarm
);
    reg [7:0] bad_stop;
    reg [7:0] breaks;
    reg [7:0] bad_crc;
    reg [7:0] gaps;
    reg [7:0] lost;
    reg [7:0] retries;
    reg [7:0] clashes;
    reg [7:0] rejects;
    reg [7:0] blanks;
    reg [7:0] swaps;
    reg [15:0] packets;
    function [7:0] count;
        input [7:0] previous;
        input event_in;
        input wiping;
        begin
            if (wiping)
                count = {7'b0,event_in};
            else if (event_in && !(&previous))
                count = previous + 1'b1;
            else
                count = previous;
        end
    endfunction
    assign alarm = |(bad_stop | breaks | bad_crc | gaps | lost | clashes | rejects);
    always @* begin
        case (group)
            0: snapshot = {bad_stop,breaks,bad_crc,gaps};
            1: snapshot = {lost,retries,clashes,rejects};
            2: snapshot = {blanks,swaps,packets};
            default: snapshot = 0;
        endcase
    end
    always @(posedge clk) begin
        if (reset) begin
            bad_stop <= 0;
            breaks <= 0;
            bad_crc <= 0;
            gaps <= 0;
            lost <= 0;
            retries <= 0;
            clashes <= 0;
            rejects <= 0;
            blanks <= 0;
            swaps <= 0;
            packets <= 0;
        end else begin
            bad_stop <= count(bad_stop,framing,clear);
            breaks <= count(breaks,break_seen,clear);
            bad_crc <= count(bad_crc,crc_bad,clear);
            gaps <= count(gaps,expired,clear);
            lost <= count(lost,overrun,clear);
            retries <= count(retries,replay,clear);
            clashes <= count(clashes,conflict,clear);
            rejects <= count(rejects,refused,clear);
            blanks <= count(blanks,trip,clear);
            swaps <= count(swaps,published,clear);
            if (clear)
                packets <= {15'b0,received};
            else if (received && !(&packets))
                packets <= packets + 1'b1;
        end
    end
endmodule
