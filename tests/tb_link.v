`timescale 1ns/1ns
module tb_link;
    reg clk=0,reset=1,valid=0,abort_rx=0,take=0;
    reg [7:0] value;
    wire pending,crc_bad,expired,overrun;
    wire [55:0] request;
    packet_reader #(.TIMEOUT(10)) reader(.*);
    reg rx=1;
    wire [7:0] octet;
    wire accepted,framing,break_seen;
    uart_input #(.DIV(10)) uart(clk,reset,rx,octet,accepted,framing,break_seen);
    integer stops=0,breaks=0,bytes_seen=0;
    always #5 clk=~clk;
    always @(negedge clk) begin
        if(accepted) bytes_seen=bytes_seen+1;
        if(framing) stops=stops+1;
        if(break_seen) breaks=breaks+1;
    end
    initial #500000 $fatal(1,"link timeout");
    task automatic put(input [7:0] b);
        begin
            value=b;
            valid=1;
            @(negedge clk);
            valid=0;
        end
    endtask
    task automatic packet(input [55:0] body,input pop,input corrupt);
        integer i;
        reg [7:0] crc;
        begin
            put('ha5);
            crc=0;
            for(i=55;i>=0;i=i-1) begin
                crc=(crc<<1)^((crc[7]^body[i])?7:0);
                if(i%8==0) put(body[i +: 8]);
            end
            take=pop;
            put(crc^corrupt);
            take=0;
        end
    endtask
    task automatic serial_bit(input b,input spike);
        begin
            rx=b;
            repeat(5) @(negedge clk);
            rx=b^spike;
            @(negedge clk);
            rx=b;
            repeat(4) @(negedge clk);
        end
    endtask
    reg [7:0] pattern;
    integer k;
    initial begin
        repeat(3) @(negedge clk);
        reset=0;
        put('h5a);
        put('ha5);
        repeat(9) @(negedge clk);
        if(expired) $fatal(1,"early timeout");
        put('h12);
        repeat(10) @(negedge clk);
        if(!expired) $fatal(1,"missing timeout");
        put('ha5);
        put('h13);
        abort_rx=1;
        @(negedge clk);
        abort_rx=0;
        packet(56'h81a500a5123456,0,0);
        if(!pending || request!==56'h81a500a5123456) $fatal(1,"embedded header");
        packet(56'h01020304050607,0,0);
        if(!overrun || request!==56'h81a500a5123456) $fatal(1,"mailbox loss");
        packet(56'hfedcba98765432,1,0);
        if(!pending || overrun || request!==56'hfedcba98765432) $fatal(1,"turnover");
        packet(0,1,1);
        if(pending || !crc_bad) $fatal(1,"bad checksum accepted");
        rx=0;
        repeat(2) @(negedge clk);
        rx=1;
        repeat(20) @(negedge clk);
        if(bytes_seen || stops) $fatal(1,"false start");
        pattern='ha6;
        serial_bit(0,1);
        for(k=0;k<8;k=k+1)
            serial_bit(pattern[k],1);
        serial_bit(1,1);
        repeat(4) @(negedge clk);
        if(bytes_seen!=1 || octet!==pattern) $fatal(1,"majority vote");
        rx=0;
        repeat(240) @(negedge clk);
        if(stops!=1 || breaks!=1 || bytes_seen!=1) $fatal(1,"break repeated");
        rx=1;
        repeat(16) @(negedge clk);
        serial_bit(0,0);
        for(k=0;k<8;k=k+1)
            serial_bit(!pattern[k],0);
        serial_bit(1,0);
        repeat(4) @(negedge clk);
        if(bytes_seen!=2 || octet!==~pattern) $fatal(1,"break recovery");
        $display("PASS link timeout, overrun, simultaneous take, majority and break");
        $finish;
    end
endmodule
