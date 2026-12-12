// Row arithmetic uses pairs of adjacent bits, column zero in the LSBs.
module brush(
    input [31:0] base,
    input [15:0] mask,
    input [1:0] ink,
    input [2:0] mode,
    output reg [31:0] painted
);
    function [1:0] apply_ink;
        input [1:0] original;
        input [1:0] level;
        input [2:0] action;
        reg [2:0] sum;
        begin
            sum = {1'b0,original} + {1'b0,level};
            case (action)
                0: apply_ink = level;
                1: apply_ink = ~original;
                2: apply_ink = sum[2] ? 2'd3 : sum[1:0];
                3: apply_ink = original < level ? 0 : original-level;
                4: apply_ink = original > level ? original : level;
                5: apply_ink = original < level ? original : level;
                default: apply_ink = original;
            endcase
        end
    endfunction
    integer col;
    always @* begin
        painted = base;
        for (col=0; col<16; col=col+1)
            if (mask[col])
                painted[2*col +: 2] = apply_ink(base[2*col +: 2],ink,mode);
    end
endmodule

// Reposition a selected span within a line without touching its neighbours.
module typeset(
    input [31:0] base,
    input [3:0] first,
    input [3:0] last,
    input [1:0] mode,
    input [1:0] background,
    output reg [31:0] moved
);
    integer x;
    wire [1:0] low = base[2*first +: 2];
    wire [1:0] high = base[2*last +: 2];
    wire [31:0] left = base >> 2;
    wire [31:0] right = base << 2;
    reg [1:0] edge_ink;
    always @* begin
        moved = base;
        edge_ink = background;
        if (mode[1])
            edge_ink = mode[0] ? high : low;
        for (x=0; x<16; x=x+1) begin
            if (x >= first && x <= last) begin
                if (mode[0]) begin
                    if (x == first)
                        moved[2*x +: 2] = edge_ink;
                    else
                        moved[2*x +: 2] = right[2*x +: 2];
                end else begin
                    if (x == last)
                        moved[2*x +: 2] = edge_ink;
                    else
                        moved[2*x +: 2] = left[2*x +: 2];
                end
            end
        end
    end
endmodule
