`timescale 1ns/1ns
module tb_panel;
    reg clk=0,reset=1,issue=0,boundary=0;
    reg [7:0] op,arg;
    reg [31:0] data;
    reg [2:0] scan_row=0;
    wire [31:0] scan_word,result;
    wire [15:0] edition,draft_limit;
    wire [7:0] dirty,status,draft_dwell;
    wire editing,done,publish;
    reg [7:0] live_dwell=16;
    reg [15:0] live_limit=0;
    cue_pages pages(.*);
    always #5 clk=~clk;
    initial #500000 $fatal(1,"panel timeout");
    task automatic start_cmd(input [7:0] o,input [7:0] a,input [31:0] d);
        begin
            op=o;
            arg=a;
            data=d;
            issue=1;
            @(negedge clk);
            issue=0;
        end
    endtask
    task automatic cmd(input [7:0] o,input [7:0] a,input [31:0] d,input [7:0] s);
        begin
            start_cmd(o,a,d);
            while(!done) @(negedge clk);
            if(status!==s) $fatal(1,"status %h for %h %h %h",status,o,a,d);
        end
    endtask
    reg [31:0] reference[0:7];
    integer i,j,x,level,mode;
    reg [15:0] mask;
    reg [31:0] value;
    reg [31:0] old_row;
    integer old,updated;
    task automatic compare_all;
        integer k;
        begin
            for(k=0;k<8;k=k+1) begin
                cmd('h18,'h80+k,0,0);
                if(result!==reference[k])
                    $fatal(1,"row %0d: %h want %h",k,result,reference[k]);
            end
        end
    endtask
    initial begin
        repeat(3) @(negedge clk);
        reset=0;
        cmd('h18,'h80,0,3);
        cmd('h10,0,0,0);
        cmd('h1b,'h70,'h1f0,0);
        if(result!==0) $fatal(1,"empty footprint");
        cmd('h12,'h70,'h3ffff,0);
        cmd('h1b,'h70,'h3f0,0);
        if(result!==32'h80ffffff) $fatal(1,"full page");
        cmd('h1b,'h52,'h273,0);
        if(result!==32'h143c00f8) $fatal(1,"clipped rectangle");
        cmd('h1b,'h70,'h0f0,2);
        cmd('h1b,'h07,'h1f0,2);
        cmd('h1b,'h70,'h10f,2);
        cmd('h12,'h70,'h4ffff,0);
        if(dirty!==0 || result[15:8]!==255) $fatal(1,"undo mask");
        cmd('h15,0,0,2);
        cmd('h15,0,'hffffff,0);
        if(draft_limit!==65535 || draft_dwell!==255) $fatal(1,"style");
        cmd('h16,0,0,0);
        cmd('h10,1,0,0);
        if(draft_dwell!==16 || draft_limit!==0) $fatal(1,"leaked style");
        for(i=0;i<8;i=i+1) begin
            reference[i]=$random;
            cmd('h11,i,reference[i],0);
        end
        cmd('h14,'h50,2,0);
        for(i=7;i>=2;i=i-1)
            reference[i]=reference[i-2];
        compare_all;
        cmd('h14,'h72,0,0);
        for(i=0;i<6;i=i+1)
            reference[i]=reference[i+2];
        compare_all;
        cmd('h14,'h70,1,2);
        cmd('h13,'h70,'h0c,2);
        cmd('h12,'h77,'h180000,2);
        cmd('h12,'h78,0,2);
        compare_all;
        for(mode=0;mode<6;mode=mode+1) begin
            for(level=0;level<4;level=level+1) begin
                mask=$random;
                cmd('h12,'h61,(mode<<18)|(level<<16)|mask,0);
                for(i=1;i<=6;i=i+1) begin
                    for(x=0;x<16;x=x+1) if(mask[x]) begin
                        old=reference[i][2*x +: 2];
                        case(mode)
                            0: updated=level;
                            1: updated=3-old;
                            2: updated=old+level>3?3:old+level;
                            3: updated=old<level?0:old-level;
                            4: updated=old>level?old:level;
                            5: updated=old<level?old:level;
                        endcase
                        reference[i][2*x +: 2]=updated;
                    end
                end
                compare_all;
            end
        end
        for(mode=0;mode<4;mode=mode+1) begin
            value=$random;
            cmd('h11,2,value,0);
            cmd('h13,'h22,'h8c2+(mode<<8),0);
            old_row=value;
            for(j=2;j<=12;j=j+1) begin
                if(mode%2) begin
                    if(j==2) value[4 +: 2]=mode==3?old_row[25:24]:2;
                    else value[2*j +: 2]=old_row[2*j-2 +: 2];
                end else begin
                    if(j==12) value[24 +: 2]=mode==2?old_row[5:4]:2;
                    else value[2*j +: 2]=old_row[2*j+2 +: 2];
                end
            end
            reference[2]=value;
            compare_all;
        end
        cmd('h19,2,0,0);
        reference[2]=0;
        compare_all;
        start_cmd('h17,0,0);
        repeat(300) begin
            @(negedge clk);
            if(done || scan_word!==0 || edition!==0) $fatal(1,"early swap");
        end
        boundary=1;
        @(negedge clk);
        boundary=0;
        @(negedge clk);
        if(!done || edition!==1 || editing || dirty!=0) $fatal(1,"publish");
        for(i=0;i<8;i=i+1) begin
            scan_row=i;
            @(negedge clk);
            if(scan_word!==reference[i]) $fatal(1,"scan binding");
        end
        cmd('h10,1,1,0);
        compare_all;
        start_cmd('h17,0,0);
        repeat(280) @(negedge clk);
        reset=1;
        @(negedge clk);
        reset=0;
        boundary=1;
        @(negedge clk);
        if(edition || editing || publish || done || scan_word!=0) $fatal(1,"orphan");
        $display("PASS panel overlap, arithmetic, guard, abort, proof");
        $finish;
    end
endmodule
