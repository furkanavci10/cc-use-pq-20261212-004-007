RTL := cue_board.v $(sort $(wildcard link/*.v panel/*.v))
OUT ?= /tmp/cue-board
OPTS ?=
.PHONY: test synth demo panel link show

test: link panel show

$(OUT):
	mkdir -p "$@"

link panel show: | $(OUT)
	iverilog -g2012 -Wall -s tb_$@ -o $(OUT)/$@ $(RTL) tests/tb_$@.v
	vvp $(OUT)/$@ $(OPTS) +wave=$(OUT)/$@.vcd

demo: show
	test -s $(OUT)/show.vcd
	awk '/^\$$var/ {id[$$5]=$$4} /^#[0-9]/ {t=substr($$0,2)} $$0=="1"id["sclk"]{bits++} $$0=="1"id["latch"]{if(bits!=16)exit 1;bits=0;slots++} $$0=="1"id["frame_start"]{if(slots!=16)exit 1;slots=0;frames++;if(frames>1 && (t-last)<9040)exit 1;last=t} END{print "VCD complete frames",frames;if(frames<3)exit 1}' $(OUT)/show.vcd

synth: | $(OUT)
	yosys -ql $(OUT)/synth.log -p 'read_verilog $(RTL); hierarchy -check -top cue_board; proc; check -assert; select -assert-none t:$$dlatch; synth -flatten -top cue_board; check -assert; select -assert-none t:$$_DLATCH*; stat; write_json $(OUT)/board.json'
	awk '/=== cue_board ===/{p=1}p&&/Number of cells:/{n=$$4}END{print "mapped cells",n; if(n<=0||n>22000)exit 1}' $(OUT)/synth.log
	grep -A 20 '=== cue_board ===' $(OUT)/synth.log | tail -21
