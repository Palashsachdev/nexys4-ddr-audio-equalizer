# Project packaging notes

## Included
- Seven RTL modules extracted into individual `.v` files from the supplied Word source document.
- The self-checking testbench source from the same document.
- The supplied six-page PDF report and original Word source document.

## Not present in the supplied files
- `sine_256.hex` (DDS sine lookup table).
- `fir_lpf.hex`, `fir_bpf.hex`, and `fir_hpf.hex` (FIR coefficient ROM contents).
- Nexys 4 DDR XDC pin-constraint file.
- A simulator transcript / recorded simulation pass-fail evidence.

The RTL references the four `.hex` files through `$readmemh`, so they are required for a complete simulation/synthesis flow. The board XDC is required to map top-level ports to physical FPGA pins and apply the clock constraint. Retrieve these exact assets from the original Vivado project before claiming the repository is a complete, directly buildable hardware project.
