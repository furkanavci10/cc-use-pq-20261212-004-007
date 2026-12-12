module cue_board #(
    parameter DIV = 32
)(
    input clk,
    input reset,
    input rx,
    output tx,
    output [2:0] row,
    output sdata,
    output sclk,
    output latch,
    output oe_n,
    output plane,
    output frame_start,
    output alarm,
    output active
);
    wire [7:0] octet;
    wire byte_valid;
    wire framing;
    wire break_seen;
    wire bad_crc;
    wire gap;
    wire overrun;
    wire pending;
    wire take;
    wire [55:0] request;
    wire [55:0] reply;
    wire offer;
    wire idle;
    wire issue;
    wire [7:0] op;
    wire [7:0] arg;
    wire [31:0] data;
    wire done;
    wire [7:0] status;
    wire [31:0] result;
    wire editing;
    wire [15:0] edition;
    wire [7:0] dirty;
    wire [7:0] dwell;
    wire [15:0] limit;
    wire [7:0] draft_dwell;
    wire [15:0] draft_limit;
    wire [15:0] age;
    wire [31:0] frames;
    wire [31:0] lit_frames;
    wire has_page;
    wire manual;
    wire expired;
    wire publish;
    wire boundary;
    wire [2:0] fetch_row;
    wire [31:0] pixels;
    wire control;
    wire [1:0] action;
    wire applied;
    wire trip;
    wire clear;
    wire replay;
    wire conflict;
    wire refused;
    wire [31:0] snapshot;
    wire sample;
    wire sampled;
    wire available;
    wire [31:0] readout;

    raster_meter monitor(
        .clk(clk), .reset(reset), .sclk(sclk), .sdata(sdata),
        .latch(latch), .row(row), .plane(plane), .oe_n(oe_n),
        .frame_start(frame_start), .active(active),
        .dwell(dwell), .edition(edition), .frames(frames),
        .sample(sample), .sampled(sampled), .available(available),
        .selector(arg[3:0]), .readout(readout)
    );

    uart_input #(.DIV(DIV)) receiver(
        .clk(clk), .reset(reset), .rx(rx),
        .value(octet), .valid(byte_valid),
        .framing(framing), .break_seen(break_seen)
    );
    packet_reader #(.TIMEOUT(32*DIV)) decoder(
        .clk(clk), .reset(reset),
        .valid(byte_valid), .value(octet),
        .abort_rx(framing || break_seen),
        .take(take), .pending(pending), .request(request),
        .crc_bad(bad_crc), .expired(gap), .overrun(overrun)
    );
    dispatcher service(
        .clk(clk), .reset(reset),
        .pending(pending), .request(request), .take(take),
        .idle(idle), .offer(offer), .reply(reply),
        .issue(issue), .op(op), .arg(arg), .data(data),
        .done(done), .status(status), .result(result),
        .edition(edition), .dirty(dirty), .editing(editing),
        .dwell(dwell), .limit(limit), .age(age),
        .frames(frames), .lit_frames(lit_frames),
        .manual(manual), .expired(expired), .enabled(active),
        .has_page(has_page), .control(control),
        .action(action), .applied(applied),
        .sample(sample), .sampled(sampled),
        .available(available), .readout(readout),
        .alarm(alarm), .snapshot(snapshot), .clear(clear),
        .replay(replay), .conflict(conflict), .refused(refused)
    );
    packet_writer #(.DIV(DIV)) replies(
        .clk(clk), .reset(reset),
        .offer(offer), .reply(reply), .idle(idle), .tx(tx)
    );
    link_health counters(
        .clk(clk), .reset(reset), .clear(clear),
        .framing(framing), .break_seen(break_seen),
        .crc_bad(bad_crc), .expired(gap), .overrun(overrun),
        .replay(replay), .conflict(conflict), .refused(refused),
        .trip(trip), .published(publish), .received(take),
        .group(arg[1:0]), .snapshot(snapshot), .alarm(alarm)
    );
    cue_pages store(
        .clk(clk), .reset(reset), .issue(issue),
        .op(op), .arg(arg), .data(data),
        .boundary(boundary), .scan_row(fetch_row),
        .scan_word(pixels), .editing(editing),
        .edition(edition), .dirty(dirty), .done(done),
        .status(status), .result(result), .publish(publish),
        .draft_dwell(draft_dwell), .draft_limit(draft_limit),
        .live_dwell(dwell), .live_limit(limit)
    );
    exposure timer(
        .clk(clk), .reset(reset), .boundary(boundary),
        .publish(publish), .draft_dwell(draft_dwell),
        .draft_limit(draft_limit), .control(control),
        .action(action), .applied(applied), .dwell(dwell),
        .limit(limit), .age(age), .frames(frames),
        .lit_frames(lit_frames), .manual(manual),
        .expired(expired), .has_page(has_page),
        .trip(trip), .enabled(active)
    );
    raster scan(
        .clk(clk), .reset(reset), .enabled(active),
        .dwell(dwell), .pixels(pixels), .fetch_row(fetch_row),
        .boundary(boundary), .row(row), .sdata(sdata),
        .sclk(sclk), .latch(latch), .oe_n(oe_n),
        .plane(plane), .frame_start(frame_start)
    );
endmodule
