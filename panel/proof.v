// Measure a draft without exporting all eight rows. Only nonzero ink at
// or above the selected contrast threshold contributes to the footprint.
module proof(
    input clk,
    input reset,
    input start,
    input [2:0] top_row,
    input [2:0] bottom_row,
    input [3:0] left,
    input [3:0] right,
    input [1:0] threshold,
    output reg [2:0] address,
    input [31:0] word,
    output reg ready,
    output [31:0] report
);
    localparam IDLE=0, FETCH=1, COLUMN=2, NEXT_LINE=3;
    reg [1:0] state;
    reg [7:0] rows;
    reg [15:0] columns;
    reg [7:0] total;
    reg [3:0] x;
    reg [31:0] line;
    wire hit = line[1:0] >= threshold && line[1:0] != 0;
    assign report = {total,rows,columns};
    always @(posedge clk) begin
        if (reset) begin
            address <= 0;
            ready <= 0;
            state <= IDLE;
            rows <= 0;
            columns <= 0;
            total <= 0;
            x <= 0;
            line <= 0;
        end else begin
            ready <= 0;
            case (state)
                IDLE: if (start) begin
                    address <= top_row;
                    columns <= 0;
                    rows <= 0;
                    total <= 0;
                    state <= FETCH;
                end
                FETCH: begin
                    line <= word;
                    x <= 0;
                    state <= COLUMN;
                end
                COLUMN: begin
                    if (hit && x >= left) begin
                        rows[address] <= 1;
                        columns[x] <= 1;
                        total <= total + 1'b1;
                    end
                    line <= line >> 2;
                    x <= x + 1'b1;
                    if (x == right)
                        state <= NEXT_LINE;
                end
                NEXT_LINE: begin
                    if (address == bottom_row) begin
                        ready <= 1;
                        state <= IDLE;
                    end else begin
                        address <= address + 1'b1;
                        state <= FETCH;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
