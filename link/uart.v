// 8N1. Three centre samples tolerate a single narrow spike per bit.
module uart_input #(
    parameter DIV = 32
)(
    input clk,
    input reset,
    input rx,
    output reg [7:0] value,
    output reg valid,
    output reg framing,
    output reg break_seen
);
    (* async_reg = "true" *) reg [1:0] sync;
    reg previous;
    wire falling = previous && !sync[1];
    always @(posedge clk) begin
        if (reset) begin
            sync <= 2'b11;
            previous <= 1;
        end else begin
            sync <= {sync[0],rx};
            previous <= sync[1];
        end
    end

    localparam IDLE=0, START=1, DATA=2, STOP=3, RECOVER=4;
    reg [2:0] state;
    reg [15:0] phase;
    reg [2:0] index;
    reg [7:0] partial;
    reg [1:0] votes;
    reg [19:0] low_time;
    wire centre = phase == DIV/2;
    wire majority = votes == 2 || (votes == 1 && sync[1]);
    wire sample_end = phase == DIV/2 + 1;
    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            phase <= 0;
            index <= 0;
            votes <= 0;
            value <= 0;
            partial <= 0;
            valid <= 0;
            framing <= 0;
            low_time <= 0;
            break_seen <= 0;
        end else begin
            valid <= 0;
            framing <= 0;
            break_seen <= 0;
            if (sync[1])
                low_time <= 0;
            else if (low_time < 11*DIV) begin
                low_time <= low_time + 1'b1;
                if (low_time == 11*DIV-1)
                    break_seen <= 1;
            end

            if (state == IDLE) begin
                if (falling) begin
                    state <= START;
                    phase <= 1;
                end
            end else if (state == RECOVER) begin
                if (!sync[1])
                    phase <= 0;
                else if (phase == DIV-1)
                    state <= IDLE;
                else
                    phase <= phase + 1'b1;
            end else begin
                if (phase == DIV-1)
                    phase <= 0;
                else
                    phase <= phase + 1'b1;
                if (phase == DIV/2-1)
                    votes <= {1'b0,sync[1]};
                if (centre)
                    votes <= votes + sync[1];
                if (sample_end) begin
                    case (state)
                        START: begin
                            if (majority)
                                state <= IDLE;
                            else begin
                                state <= DATA;
                                index <= 0;
                            end
                        end
                        DATA: begin
                            partial[index] <= majority;
                            index <= index + 1'b1;
                            if (index == 7)
                                state <= STOP;
                        end
                        STOP: begin
                            if (majority) begin
                                value <= partial;
                                valid <= 1;
                                state <= IDLE;
                            end else begin
                                framing <= 1;
                                state <= RECOVER;
                                phase <= 0;
                            end
                        end
                        default: state <= IDLE;
                    endcase
                end
            end
        end
    end
endmodule

module uart_output #(
    parameter DIV = 32
)(
    input clk,
    input reset,
    input send,
    input [7:0] value,
    output ready,
    output tx
);
    reg [9:0] serial;
    reg [3:0] left;
    reg [15:0] divider;
    assign tx = serial[0];
    assign ready = left == 0;
    always @(posedge clk) begin
        if (reset) begin
            serial <= 10'h3ff;
            left <= 0;
            divider <= 0;
        end else if (ready) begin
            if (send) begin
                serial <= {1'b1,value,1'b0};
                left <= 10;
                divider <= DIV-1;
            end
        end else if (divider != 0) begin
            divider <= divider - 1'b1;
        end else begin
            divider <= DIV-1;
            serial <= {1'b1,serial[9:1]};
            left <= left - 1'b1;
        end
    end
endmodule
