`timescale 1ns/1ns
module tb_show;
    localparam D=8;
    reg clk=0;
    reg reset=1;
    reg rx=1;
    wire tx, sdata, sclk, latch, oe_n, plane, frame_start, alarm, active;
    wire [2:0] row;
    cue_board #(.DIV(D)) dut(.*);
    always #5 clk = ~clk;
    initial #10000000 $fatal(1,"serial test stalled");

    function automatic [7:0] crc8(input [55:0] payload);
        integer k;
        reg [7:0] c;
        begin
            c=0;
            for(k=55;k>=0;k=k-1)
                c=(c<<1) ^ ((c[7]^payload[k]) ? 7 : 0);
            crc8=c;
        end
    endfunction
    reg [31:0] desired[0:7];
    function automatic [15:0] checksum(input integer rows);
        integer i,k;
        reg [15:0] c;
        begin
            c='1;
            for(i=0;i<rows;i=i+1)
                for(k=31;k>=0;k=k-1)
                    c=(c<<1) ^ ((c[15]^desired[i][k]) ? 16'h1021 : 0);
            checksum=c;
        end
    endfunction
    task automatic send_byte(input [7:0] v);
        integer k;
        begin
            rx=0;
            repeat(D) @(negedge clk);
            for(k=0;k<8;k=k+1) begin
                rx=v[k];
                repeat(D) @(negedge clk);
            end
            rx=1;
            repeat(D) @(negedge clk);
        end
    endtask
    task automatic send(input [55:0] body,input bad);
        integer j;
        begin
            send_byte('ha5);
            for(j=6;j>=0;j=j-1)
                send_byte(body[j*8 +: 8]);
            send_byte(crc8(body)^bad);
        end
    endtask
    task automatic receive_byte(output reg [7:0] v);
        integer k;
        begin
            @(negedge tx);
            repeat(D/2) @(negedge clk);
            if(tx!==0) $fatal(1,"short start");
            for(k=0;k<8;k=k+1) begin
                repeat(D) @(negedge clk);
                v[k]=tx;
            end
            repeat(D) @(negedge clk);
            if(tx!==1) $fatal(1,"short stop");
        end
    endtask
    reg [55:0] reply;
    wire [31:0] result = reply[31:0];
    wire [7:0] flags = reply[39:32];
    task automatic receive(input [7:0] id,input [7:0] code);
        reg [7:0] v;
        integer j;
        begin
            receive_byte(v);
            if(v!==8'h5a) $fatal(1,"bad reply header");
            for(j=6;j>=0;j=j-1) begin
                receive_byte(v);
                reply[j*8 +: 8]=v;
            end
            receive_byte(v);
            if(v!==crc8(reply)) $fatal(1,"response CRC");
            if(reply[55:40]!=={id,code})
                $fatal(1,"id/status %h, expected %h",reply,{id,code});
            repeat(D) @(negedge clk);
        end
    endtask
    reg [7:0] seq_no;
    task automatic exchange(input [7:0] op,input [7:0] arg,
                            input [31:0] data,input [7:0] code);
        begin
            fork
                send({seq_no,op,arg,data},0);
                receive(seq_no,code);
            join
            $display("t=%0t seq=%h op=%h arg=%h data=%h status=%h flags=%h out=%h",
                      $time,seq_no,op,arg,data,code,flags,result);
            seq_no=seq_no+1'b1;
        end
    endtask

    // Independent receiver for the shift chain. Verify every slot, including
    // dark frames and the transition immediately following a page change.
    integer edges,slot,ticks,visible_ticks,frames_seen,k;
    integer period,slot_ticks;
    reg [15:0] serial;
    reg [31:0] decoded[0:7];
    reg [31:0] expected[0:7];
    reg [31:0] previous[0:7];
    reg last_sclk,last_latch,last_dark,last_data,watching,lit;
    reg [2:0] last_row;
    integer unit,selected,quota,wait_cycles,noise;
    integer expected_unit;
    integer snapshot_unit;
    integer edition_seen;
    integer first_seen;
    reg [31:0] word;
    reg [31:0] replacement;
    reg [15:0] sig;
    reg arm;
    reg [55:0] saved;
    reg [1023:0] wave;
    integer counted;
    integer peak;
    integer load;
    integer energy;
    integer total_light;
    integer i;
    always @(negedge clk) begin
        if(reset) begin
            edges=0;
            slot=0;
            ticks=0;
            visible_ticks=0;
            frames_seen=0;
            last_sclk=0;
            last_latch=0;
            last_dark=1;
            watching=0;
            last_data=0;
            last_row=0;
            slot_ticks=0;
            lit=0;
            total_light=0;
        end else begin
            ticks=ticks+1;
            if((sclk||latch||last_row!=row) && (!oe_n||!last_dark))
                $fatal(1,"unblanked address or shift");
            if(sclk && (last_sclk || last_data!=sdata))
                $fatal(1,"clock width/setup");
            if(sclk) begin
                if(edges>=16) $fatal(1,"extra bit");
                serial[edges]=sdata;
                edges=edges+1;
            end
            if(latch) begin
                if(edges!=16 || last_latch || row!=last_row || sclk)
                    $fatal(1,"latch interval");
                if({row,plane}!==slot[3:0]) $fatal(1,"order");
                for(k=0;k<16;k=k+1)
                    decoded[row][2*k+plane]=serial[k];
                edges=0;
                slot=slot+1;
            end
            if(!oe_n) begin
                if(!active || latch || sclk) $fatal(1,"forbidden light");
                visible_ticks=visible_ticks+1;
                slot_ticks=slot_ticks+1;
                for(k=0;k<16;k=k+1)
                    total_light=total_light+serial[k];
            end
            if(oe_n && !last_dark) begin
                if(slot_ticks!==snapshot_unit*(plane?2:1)) $fatal(1,"pulse width");
                slot_ticks=0;
            end
            if(frame_start) begin
                if(slot!=16 || edges!=0) $fatal(1,"short raster");
                if(watching) begin
                    if(visible_ticks!==(lit?24*snapshot_unit:0))
                        $fatal(1,"dose");
                    period=16*55+24*snapshot_unit;
                    if(ticks!==period) $fatal(1,"period %0d vs %0d",ticks,period);
                    for(k=0;k<8;k=k+1)
                        if(decoded[k]!==previous[k])
                            $fatal(1,"torn page row=%0d got=%h want=%h",k,decoded[k],previous[k]);
                    if(lit || visible_ticks || edition_seen>0)
                        $display("FRAME n=%0d edition=%0d lit=%b duration=%0d enable=%0d energy=%0d row%0d=%h",
                            frames_seen,edition_seen,lit,ticks,visible_ticks,total_light,selected,decoded[selected]);
                end
                if(dut.edition!=edition_seen) begin
                    if(!arm || dut.edition!=edition_seen+1) $fatal(1,"unrequested publish");
                    edition_seen=dut.edition;
                    expected_unit=unit;
                    for(k=0;k<8;k=k+1)
                        expected[k]=desired[k];
                    arm=0;
                    first_seen=frames_seen;
                end
                for(k=0;k<8;k=k+1)
                    previous[k]=expected[k];
                frames_seen=frames_seen+1;
                snapshot_unit=expected_unit;
                lit=active;
                watching=1;
                slot=0;
                ticks=0;
                visible_ticks=0;
                total_light=0;
            end
            last_row=row;
            last_dark=oe_n;
            last_sclk=sclk;
            last_latch=latch;
            last_data=sdata;
        end
    end
    initial begin
        if(!$value$plusargs("wave=%s",wave)) wave="/tmp/show.vcd";
        $dumpfile(wave);
        $dumpvars(1,dut);
        if(!$value$plusargs("word=%h",word)) word=32'he41b8421;
        if(!$value$plusargs("row=%d",selected)) selected=3;
        if(!$value$plusargs("unit=%d",unit)) unit=9;
        if(!$value$plusargs("delay=%d",wait_cycles)) wait_cycles=0;
        if(!$value$plusargs("noise=%d",noise)) noise=0;
        if(!$value$plusargs("limit=%d",quota)) quota=3;
        if(unit<1 || unit>255 || selected<0 || selected>7 || quota<1 || quota>50)
            $fatal(1,"invalid show configuration");
        $display("SHOW word=%h row=%0d unit=%0d delay=%0d noise=%0d limit=%0d",
            word,selected,unit,wait_cycles,noise,quota);
        for(i=0;i<8;i=i+1) begin
            desired[i]=0;
            expected[i]=0;
        end
        edition_seen=0;
        arm=0;
        expected_unit=16;
        seq_no=8'hf8;
        repeat(5) @(negedge clk);
        reset=0;
        repeat(12) @(negedge clk);
        exchange('h05,1,0,8);
        exchange('h11,selected,word,3);
        exchange('h10,0,4,6);
        exchange('h10,0,0,0);
        exchange('h10,1,0,4);
        if(noise) begin
            send_byte('ha5);
            send_byte(8'h99);
            repeat(40*D) @(negedge clk);
            rx=0;
            repeat(14*D) @(negedge clk);
            rx=1;
            repeat(4*D) @(negedge clk);
        end
        send({seq_no,8'h11,selected[7:0],~word},1);
        repeat(30) @(negedge clk);
        exchange('h03,0,0,0);
        if(result!==(noise?32'h01010101:32'h00000100)) $fatal(1,"link counters %h",result);
        exchange('h18,8'h80+selected,0,0);
        if(result!==0) $fatal(1,"bad CRC wrote page");
        exchange('h11,selected,word,0);
        desired[selected]=word;
        exchange('h15,0,unit,0);
        exchange('h18,selected,0,0);
        if(result!==0) $fatal(1,"early exposure");
        sig=checksum(8);
        exchange('h17,1,sig^1,5);
        if(!flags[0] || active || result!==sig) $fatal(1,"guard");
        exchange('h1a,1,0,0);
        if(result!==sig) $fatal(1,"signature");
        repeat(wait_cycles) @(negedge clk);
        arm=1;
        exchange('h17,1,sig,0);
        if(arm || !flags[1] || result!=={16'd1,sig}) $fatal(1,"early ack");
        saved=reply;
        seq_no=seq_no-1'b1;
        exchange('h17,1,sig,0);
        if(reply!==saved) $fatal(1,"replay changed");
        seq_no=seq_no-1'b1;
        exchange('h16,0,0,1);
        exchange('h03,1,0,0);
        if(result[23:8]!==16'h0101) $fatal(1,"retry stats");
        exchange('h04,0,0,0);
        if(alarm) $fatal(1,"alarm not cleared");
        exchange('h05,0,0,0);
        exchange('h05,1,0,0);
        if(result!=={16'd1,unit[7:0],8'd1}) $fatal(1,"meter tag");
        energy=0;
        peak=0;
        for(i=0;i<16;i=i+1)
            energy=energy+word[i*2 +: 2]*unit;
        for(i=0;i<2;i=i+1) begin
            load=0;
            for(counted=0;counted<16;counted=counted+1)
                load=load+word[counted*2+i];
            if(load>peak) peak=load;
        end
        exchange('h05,2,0,0);
        if(result!=={10'b0,peak[4:0],energy[16:0]}) $fatal(1,"meter dose %h",result);
        exchange('h05,3,0,0);
        if(result[31:16]!==880+24*unit || result[15:0]!==24*unit)
            $fatal(1,"meter clocks %h",result);
        exchange('h05,4+selected/2,0,0);
        if(result!==(energy<<(16*(selected%2)))) $fatal(1,"row dose");
        exchange('h02,1,0,0);
        if(active || !flags[2]) $fatal(1,"manual blackout");
        exchange('h10,1,1,0);
        replacement=~word;
        desired[selected]=replacement;
        exchange('h11,selected,replacement,0);
        exchange('h15,0,quota*256+unit,0);
        arm=1;
        exchange('h17,0,0,0);
        if(active || arm) $fatal(1,"commit bypassed blackout");
        exchange('h02,0,0,0);
        if(active) $fatal(1,"keep woke black");
        exchange('h02,2,0,0);
        if(!active) $fatal(1,"resume failed");
        repeat(quota) @(posedge frame_start);
        @(negedge clk);
        if(active || !dut.expired || dut.age!=quota) $fatal(1,"expiry");
        exchange('h18,selected,0,0);
        if(result!==replacement) $fatal(1,"lost retired page");
        exchange('h02,0,0,0);
        if(!active) $fatal(1,"keep failed");
        wait(!oe_n);
        @(negedge clk);
        reset=1;
        repeat(2) @(negedge clk);
        if(!oe_n || sclk || latch || !tx || active || alarm) $fatal(1,"reset pins");
        $display("PASS show frames_before_second_commit=%0d signature=%h peak=%0d dose=%0d",first_seen,sig,peak,energy);
        $finish;
    end
endmodule
