CDC := ../../core/target/pocket/file_size_cdc.sv ../../core/target/pocket/sync_fifo.sv

file_size_cdc_tb: file_size_cdc.cpp $(CDC) dcfifo.sv
	verilator --cc --exe --build -O3 -Wno-fatal --top-module file_size_cdc \
		$(CDC) dcfifo.sv file_size_cdc.cpp -CFLAGS "-O2" -o ../$@

clean:
	rm -rf obj_dir file_size_cdc_tb

.PHONY: clean
