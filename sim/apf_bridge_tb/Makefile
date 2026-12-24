CDC := ../../core/target/pocket/file_size_cdc.sv ../../core/target/pocket/sync_fifo.sv
SLEEP := ../../rtl/chipbox/sleep_control.sv

file_size_cdc_tb: file_size_cdc.cpp $(CDC) dcfifo.sv
	verilator --cc --exe --build -O3 -Wno-fatal --top-module file_size_cdc \
		$(CDC) dcfifo.sv file_size_cdc.cpp -CFLAGS "-O2" -o ../$@

sleep_control_tb: sleep_control.cpp $(SLEEP)
	verilator --cc --exe --build -O3 -Wno-fatal --top-module sleep_control \
		$(SLEEP) sleep_control.cpp -CFLAGS "-O2" -o ../$@

clean:
	rm -rf obj_dir file_size_cdc_tb sleep_control_tb

.PHONY: clean
