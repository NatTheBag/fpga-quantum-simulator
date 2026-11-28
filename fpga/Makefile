TOP := goboard_top
RTL := ../rtl/qc_core.v ../rtl/UART_RX.v ../rtl/UART_TX.v
PCF := Go_Board_Constraints.pcf 
BUILD := build 
FREQ := 25

all: $(BUILD)/qc_fpga.bin 

$(BUILD):
	mkdir -p $(BUILD)

$(BUILD)/qc_fpga.json: $(RTL) | $(BUILD)
	yosys -q -l $(BUILD)/yosys.log -p "read_verilog $(RTL); synth_ice40 -top $(TOP) -json $@"

$(BUILD)/qc_fpga.asc: $(BUILD)/qc_fpga.json $(PCF)
	nextpnr-ice40 --hx1k --package vq100 --freq $(FREQ) --json $< --pcf $(PCF) \
	    --asc $@ --log $(BUILD)/nextpnr.log --report $(BUILD)/report.json

$(BUILD)/qc_fpga.bin: $(BUILD)/qc_fpga.asc
	icepack $< $@

report: $(BUILD)/qc_fpga.asc
	@grep -E "ICESTORM_(LC|RAM|IO): +[0-9]+/" $(BUILD)/nextpnr.log | tail -3
	@grep "Max frequency" $(BUILD)/nextpnr.log | tail -1

prog: $(BUILD)/qc_fpga.bin
	iceprog $<

clean:
	rm -rf $(BUILD)

.PHONY: all report prog clean
