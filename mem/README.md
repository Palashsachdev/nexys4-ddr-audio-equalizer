# Memory initialization files

The RTL expects these files through `$readmemh`: `sine_256.hex`, `fir_lpf.hex`, `fir_bpf.hex`, and `fir_hpf.hex`. They were referenced by the supplied Verilog but were not included in the uploaded Word document or PDF report. Copy the exact files from your original Vivado project into this directory. Ensure Vivado simulation and synthesis can resolve the paths (or update the RTL parameters). Do not use empty placeholder files: the ROM contents determine the generated test tone and FIR frequency responses.
