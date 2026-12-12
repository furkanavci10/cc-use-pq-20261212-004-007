// Observe the pins after the output registers. No access to the page RAM.
// Report the most recently completed raster on demand, with coherent detail
// registers held until the operator requests another sample.
module raster_meter(
    input clk,
    input reset,
    input sclk,
    input latch,
    input sdata,
    input [2:0] row,
    input plane,
    input oe_n,
    input frame_start,
    input active,
    input [7:0] dwell,
    input [15:0] edition,
    input [31:0] frames,
    input sample,
    input [3:0] selector,
    output reg sampled,
    output reg [31:0] readout,
    output reg available
);
    reg armed;
    reg tracking;
    reg was_clk;
    reg was_latch;
    reg was_dark;
    reg [2:0] prev_row;
    reg prev_data;
    wire rising = sclk && !was_clk;
    wire strobe = latch && !was_latch;
    reg [4:0] clocks;
    reg [4:0] ones;
    reg [4:0] current_load;
    reg [4:0] peak;
    reg [4:0] slots;
    reg [8:0] duration;
    reg [8:0] contract;
    reg [7:0] faults;
    reg [16:0] energy;
    reg [15:0] row_energy [0:7];
    reg [15:0] count;
    reg [15:0] bright;
    reg [15:0] page_id;
    reg [7:0] unit;
    reg visible;
    reg [31:0] sample_frame;
    reg [15:0] sample_edition;
    reg [7:0] sample_unit;
    reg sample_active;
    reg [7:0] sample_faults;
    reg [16:0] sample_energy;
    reg [15:0] sample_count;
    reg [15:0] sample_bright;
    reg [4:0] sample_peak;
    reg [15:0] sample_rows [0:7];
    integer r;
    wire [7:0] end_faults = faults |
        ((slots != 16 || clocks != 0) ? 8'h40 : 0) |
        ((duration != contract || !oe_n) ? 8'h80 : 0);
    always @* begin
        case (selector)
            0: readout = sample_frame;
            1: readout = {sample_edition,sample_unit,7'b0,sample_active};
            2: readout = {sample_faults,2'b0,sample_peak,sample_energy};
            3: readout = {sample_count,sample_bright};
            4: readout = {sample_rows[1],sample_rows[0]};
            5: readout = {sample_rows[3],sample_rows[2]};
            6: readout = {sample_rows[5],sample_rows[4]};
            7: readout = {sample_rows[7],sample_rows[6]};
            default: readout = 0;
        endcase
    end
    always @(posedge clk) begin
        if (reset) begin
            armed <= 0;
            sampled <= 0;
            available <= 0;
            sample_frame <= 0;
            sample_edition <= 0;
            sample_active <= 0;
            sample_unit <= 0;
            sample_faults <= 0;
            sample_energy <= 0;
            sample_count <= 0;
            sample_bright <= 0;
            sample_peak <= 0;
            for (r=0;r<8;r=r+1)
                sample_rows[r] <= 0;
        end else begin
            sampled <= 0;
            if (sample)
                armed <= 1;
            if (frame_start && tracking && (armed || sample)) begin
                sampled <= 1;
                armed <= 0;
                available <= 1;
                sample_frame <= frames;
                sample_edition <= page_id;
                sample_active <= visible;
                sample_unit <= unit;
                sample_faults <= end_faults;
                sample_energy <= energy;
                sample_count <= count;
                sample_bright <= bright;
                sample_peak <= peak;
                for (r=0;r<8;r=r+1)
                    sample_rows[r] <= row_energy[r];
            end
        end
    end

    integer n;
    always @(posedge clk) begin
        if (reset) begin
            tracking <= 0;
            was_clk <= 0;
            was_latch <= 0;
            was_dark <= 1;
            prev_row <= 0;
            prev_data <= 0;
            clocks <= 0;
            ones <= 0;
            current_load <= 0;
            peak <= 0;
            slots <= 0;
            duration <= 0;
            contract <= 0;
            faults <= 0;
            energy <= 0;
            bright <= 0;
            count <= 0;
            page_id <= 0;
            unit <= 0;
            visible <= 0;
            for (n=0;n<8;n=n+1)
                row_energy[n] <= 0;
        end else begin
            was_clk <= sclk;
            was_latch <= latch;
            was_dark <= oe_n;
            prev_row <= row;
            prev_data <= sdata;
            if (frame_start) begin
                tracking <= 1;
                page_id <= edition;
                unit <= dwell;
                visible <= active;
                count <= 1;
                bright <= 0;
                energy <= 0;
                clocks <= 0;
                ones <= 0;
                current_load <= 0;
                slots <= 0;
                duration <= 0;
                contract <= 0;
                faults <= 0;
                peak <= 0;
                for (n=0;n<8;n=n+1)
                    row_energy[n] <= 0;
            end else if (tracking) begin
                count <= count + 1'b1;
                if ((sclk || latch || row != prev_row) && (!oe_n || !was_dark))
                    faults[0] <= 1;
                if (sclk && (was_clk || latch || sdata != prev_data))
                    faults[1] <= 1;
                if (rising) begin
                    clocks <= clocks + 1'b1;
                    ones <= ones + sdata;
                end
                if (latch && (was_latch || row != prev_row))
                    faults[2] <= 1;
                if (strobe) begin
                    if (clocks != 16)
                        faults[3] <= 1;
                    if ({row,plane} != slots[3:0])
                        faults[4] <= 1;
                    if (duration != contract)
                        faults[5] <= 1;
                    duration <= 0;
                    if (!visible)
                        contract <= 0;
                    else if (plane)
                        contract <= {unit,1'b0};
                    else
                        contract <= {1'b0,unit};
                    clocks <= 0;
                    ones <= 0;
                    slots <= slots + 1'b1;
                    current_load <= ones;
                end
                if (!oe_n) begin
                    if (current_load > peak)
                        peak <= current_load;
                    duration <= duration + 1'b1;
                    bright <= bright + 1'b1;
                    energy <= energy + current_load;
                    row_energy[row] <= row_energy[row] + current_load;
                end
            end
        end
    end
endmodule
