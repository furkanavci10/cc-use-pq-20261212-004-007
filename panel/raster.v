// A slot always includes the complete dark setup, even when inhibited.
module raster(
    input clk,
    input reset,
    input enabled,
    input [7:0] dwell,
    input [31:0] pixels,
    output reg [2:0] fetch_row,
    output boundary,
    output reg [2:0] row,
    output reg sdata,
    output reg sclk,
    output reg latch,
    output reg oe_n,
    output reg plane,
    output reg frame_start
);
    localparam FETCH=0, SETUP=1, RISE=2, FALL=3, ADDRESS=4,
               CAPTURE=5, SETTLE=6, LIGHT=7, HOLD=8, DARK=9, ADVANCE=10;
    reg [3:0] state;
    reg [15:0] bits;
    reg [3:0] column;
    reg [8:0] left;
    wire last_slot = plane && fetch_row == 7;
    assign boundary = state == ADVANCE && last_slot;
    function [15:0] extract;
        input [31:0] packed_row;
        input upper;
        integer n;
        begin
            for (n=0; n<16; n=n+1)
                extract[n] = upper ? packed_row[2*n+1] : packed_row[2*n];
        end
    endfunction
    always @(posedge clk) begin
        if (reset) begin
            state <= FETCH;
            fetch_row <= 0;
            row <= 0;
            plane <= 0;
            column <= 0;
            left <= 0;
            bits <= 0;
            sdata <= 0;
            sclk <= 0;
            latch <= 0;
            oe_n <= 1;
            frame_start <= 0;
        end else begin
            frame_start <= boundary;
            case (state)
                FETCH: begin
                    bits <= extract(pixels,plane);
                    column <= 0;
                    state <= SETUP;
                end
                SETUP: begin
                    sdata <= bits[0];
                    state <= RISE;
                end
                RISE: begin
                    sclk <= 1;
                    state <= FALL;
                end
                FALL: begin
                    sclk <= 0;
                    bits <= {1'b0,bits[15:1]};
                    column <= column + 1'b1;
                    state <= column == 15 ? ADDRESS : SETUP;
                end
                ADDRESS: begin
                    row <= fetch_row;
                    state <= CAPTURE;
                end
                CAPTURE: begin
                    latch <= 1;
                    state <= SETTLE;
                end
                SETTLE: begin
                    latch <= 0;
                    left <= plane ? {dwell,1'b0} : {1'b0,dwell};
                    state <= LIGHT;
                end
                LIGHT: begin
                    oe_n <= !enabled;
                    state <= HOLD;
                end
                HOLD: begin
                    if (left == 1) begin
                        oe_n <= 1;
                        state <= DARK;
                    end else
                        left <= left - 1'b1;
                end
                DARK: state <= ADVANCE;
                ADVANCE: begin
                    if (plane)
                        fetch_row <= fetch_row + 1'b1;
                    plane <= ~plane;
                    state <= FETCH;
                end
                default: begin
                    state <= FETCH;
                    oe_n <= 1;
                    sclk <= 0;
                    latch <= 0;
                end
            endcase
        end
    end
endmodule
