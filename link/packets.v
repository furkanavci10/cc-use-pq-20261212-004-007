module crc_step(
    input [7:0] seed,
    input [7:0] octet,
    output reg [7:0] result
);
    integer bit_no;
    always @* begin
        result = seed ^ octet;
        for (bit_no=0; bit_no<8; bit_no=bit_no+1) begin
            if (result[7])
                result = {result[6:0],1'b0} ^ 8'h07;
            else
                result = {result[6:0],1'b0};
        end
    end
endmodule

// The mailbox absorbs one request during a long vertical blank wait.
module packet_reader #(
    parameter TIMEOUT = 1024
)(
    input clk,
    input reset,
    input valid,
    input [7:0] value,
    input abort_rx,
    input take,
    output reg pending,
    output reg [55:0] request,
    output reg crc_bad,
    output reg expired,
    output reg overrun
);
    reg [3:0] position;
    reg [23:0] silence;
    reg [55:0] body;
    reg [7:0] checksum;
    wire [7:0] next_crc;
    crc_step check(checksum,value,next_crc);
    always @(posedge clk) begin
        if (reset) begin
            position <= 0;
            silence <= 0;
            body <= 0;
            checksum <= 0;
            pending <= 0;
            request <= 0;
            crc_bad <= 0;
            expired <= 0;
            overrun <= 0;
        end else begin
            crc_bad <= 0;
            expired <= 0;
            overrun <= 0;
            if (take)
                pending <= 0;
            if (abort_rx) begin
                position <= 0;
                silence <= 0;
            end else if (valid) begin
                silence <= 0;
                if (!position) begin
                    if (value == 8'ha5) begin
                        checksum <= 0;
                        position <= 1;
                    end
                end else if (position < 8) begin
                    body <= {body[47:0],value};
                    checksum <= next_crc;
                    position <= position + 1'b1;
                end else begin
                    position <= 0;
                    if (value != checksum)
                        crc_bad <= 1;
                    else if (pending && !take)
                        overrun <= 1;
                    else begin
                        pending <= 1;
                        request <= body;
                    end
                end
            end else if (position != 0) begin
                if (silence == TIMEOUT-1) begin
                    position <= 0;
                    silence <= 0;
                    expired <= 1;
                end else
                    silence <= silence + 1'b1;
            end
        end
    end
endmodule

module packet_writer #(
    parameter DIV = 32
)(
    input clk,
    input reset,
    input offer,
    input [55:0] reply,
    output idle,
    output tx
);
    localparam FREE=0, HEADER=1, PAYLOAD=2, CRC=3, DRAIN=4;
    reg [2:0] state;
    reg [55:0] body;
    reg [2:0] remaining;
    reg [7:0] checksum;
    wire [7:0] next_crc;
    reg [7:0] out_byte;
    wire ready;
    wire send = state == HEADER || state == PAYLOAD || state == CRC;
    assign idle = state == FREE;
    crc_step update(checksum,body[55:48],next_crc);
    uart_output #(.DIV(DIV)) serializer(
        .clk(clk), .reset(reset), .send(send),
        .value(out_byte), .ready(ready), .tx(tx)
    );
    always @* begin
        case (state)
            HEADER: out_byte = 8'h5a;
            PAYLOAD: out_byte = body[55:48];
            CRC: out_byte = checksum;
            default: out_byte = 8'hff;
        endcase
    end
    always @(posedge clk) begin
        if (reset) begin
            state <= FREE;
            body <= 0;
            remaining <= 0;
            checksum <= 0;
        end else if (state == FREE) begin
            if (offer) begin
                body <= reply;
                remaining <= 7;
                checksum <= 0;
                state <= HEADER;
            end
        end else if (ready) begin
            case (state)
                HEADER: state <= PAYLOAD;
                PAYLOAD: begin
                    body <= {body[47:0],8'b0};
                    checksum <= next_crc;
                    remaining <= remaining - 1'b1;
                    if (remaining == 1)
                        state <= CRC;
                end
                CRC: state <= DRAIN;
                DRAIN: state <= FREE;
                default: state <= FREE;
            endcase
        end
    end
endmodule
