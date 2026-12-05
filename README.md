# Real-Time Three-Band Audio Equalizer on the Nexys 4 DDR FPGA

A real-time, FPGA-based audio equalizer implemented in Verilog for the **Digilent Nexys 4 DDR (Artix-7 XC7A100T)**. The design acquires audio from the board's PDM MEMS microphone or an internal DDS test source, separates the signal into bass, midrange, and treble bands using three 33-tap FIR filters, applies independent gains, and sends the result to the board audio output through a PWM stage.

> **Project status / build note:** The Verilog modules and testbench transcribed from the supplied source document, plus the project report, are included. The source references memory initialization files (`sine_256.hex`, `fir_lpf.hex`, `fir_bpf.hex`, and `fir_hpf.hex`) and a board XDC constraints file, but those assets were not present in the uploaded Word/PDF files. Add the exact files from your Vivado project before expecting a complete bitstream build. See [`mem/README.md`](mem/README.md) and [`docs/PROJECT_STATUS.md`](docs/PROJECT_STATUS.md).

## Features

- Live audio input from the on-board PDM microphone.
- Internal DDS test source with a three-tone chord mode and a frequency-sweep mode.
- PDM-to-PCM conversion with a two-flip-flop input synchronizer, 128-bit decimation window, and running-average DC-offset correction.
- Three parallel 33-tap, Hamming-window FIR branches:
  - **Bass:** low-pass, nominally 0–1.2 kHz
  - **Midrange:** band-pass, nominally 1.2–4.5 kHz
  - **Treble:** high-pass, nominally 4.5–12.2 kHz
- Independent per-band gain settings: 0×, 0.5×, 1×, and 2×.
- Equalizer bypass, output mute, saturation, and 10-bit PWM audio output.
- 16-LED peak-envelope level indicator and 8-digit seven-segment status display.
- One 100 MHz system clock with clock-enable strobes for the audio sampling pipeline.

## System architecture

```text
PDM microphone ──> PDM-to-PCM ──┐
                                ├─> Source select ─> 3-band FIR bank ─> Gain / mix / saturation
DDS test source ────────────────┘                                      │
                                                                       v
                                                              10-bit PWM output
                                                                       │
                                                                  Audio output

Equalized sample ──> Peak-envelope detector ──> 16 LEDs
Switch configuration ─────────────────────────> 7-segment display
```

The audio sample rate documented for the design is approximately **24.414 kHz**. The microphone clock is **3.125 MHz** (100 MHz / 32), and the PDM receiver decimates by 128. Each FIR branch has 33 taps and a nominal 16-sample linear-phase group delay.

## Repository layout

```text
nexys4-ddr-audio-equalizer/
├── rtl/                    # Synthesizable Verilog RTL
├── tb/                     # Simulation testbench
├── mem/                    # Required ROM/coefficient initialization files (add these)
├── docs/
│   ├── project_report.pdf  # Project report
│   ├── verilog_source_reference.docx
│   └── PROJECT_STATUS.md
├── demo/                   # Add the hardware demonstration video here later
├── .gitignore
└── README.md
```

## RTL modules

| File | Responsibility |
|---|---|
| `rtl/clk_en_gen.v` | Generates the 3.125 MHz microphone clock and sample-enable pulse from the 100 MHz clock. |
| `rtl/pdm_mic_rx.v` | Synchronizes microphone data, decimates PDM to signed PCM, and removes DC offset. |
| `rtl/tone_sweep_gen.v` | Generates the internal three-tone or frequency-sweep test signal using a sine LUT and phase accumulators. |
| `rtl/fir_eq_3band.v` | Implements the bass, midrange, and treble FIR filters, gain scaling, mixing, bypass, and saturation. |
| `rtl/pwm_audio_out.v` | Converts signed audio samples to a 10-bit PWM signal and controls amplifier mute/shutdown. |
| `rtl/seven_seg_ui.v` | Displays source, EQ/bypass state, and band gains on the eight-digit display. |
| `rtl/top_nexys4_eq.v` | Integrates the design and synchronizes board controls; drives LEDs and display. |
| `tb/tb_dsp_chain.v` | Testbench with a behavioral PDM source and scenarios for EQ and DC-offset behavior. |

## Board switch controls

| Switch | Function |
|---|---|
| `SW[1:0]` | Bass gain: `00` = mute, `01` = 0.5×, `10` = 1×, `11` = 2× |
| `SW[3:2]` | Midrange gain: same encoding |
| `SW[5:4]` | Treble gain: same encoding |
| `SW[6]` | EQ: `0` = active, `1` = bypass |
| `SW[12]` | Audio: `0` = enabled, `1` = muted |
| `SW[15]` | Input: `0` = microphone, `1` = internal test source |
| `SW[14]` | Test source: `0` = three-tone chord, `1` = frequency sweep (only when `SW[15] = 1`) |
| `CPU_RESETN` | Active-low board reset |

The gain encoding is applied independently to each band. The seven-segment display reports the source, EQ/bypass state, and selected band gains.

## Open and build in Vivado

1. Clone or download this repository.
2. Open **Vivado** and create a project targeting the Nexys 4 DDR FPGA (`xc7a100t` device; select the exact board/part variant matching your board and Vivado installation).
3. Add all `.v` files from `rtl/` as design sources.
4. Add `mem/sine_256.hex` and the three FIR coefficient files once you have added them. Keep the filenames and paths consistent with the RTL parameters, or update the parameters/file paths in the RTL.
5. Add the Nexys 4 DDR `.xdc` constraints file from your original hardware project. The XDC is not included in this repository because it was not present in the supplied files.
6. Set `top_nexys4_eq` as the synthesis top module.
7. Run **Synthesis**, **Implementation**, and **Generate Bitstream**.
8. Program the Nexys 4 DDR and test the microphone/test-source modes and switch controls.

### Simulation

1. Add the RTL files and `tb/tb_dsp_chain.v` to a Vivado simulation project.
2. Add the required `.hex` initialization files to the simulation sources and ensure the simulator can resolve the paths used by `$readmemh`.
3. Set `tb_dsp_chain` as the simulation top and run behavioral simulation.

The report documents the intended test scenarios, but does not include a simulator transcript or recorded pass/fail results. Do not describe the testbench as passing until you have run it and captured the results.

## Demo video

The `demo/` folder is reserved for a future hardware demonstration. When ready, place your video there, for example:

```text
demo/audio_equalizer_demo.mp4
```

Then add a link in this section:

```markdown
[Watch the hardware demonstration](demo/audio_equalizer_demo.mp4)
```

For a large video, consider using a GitHub Release or Git LFS rather than committing a very large binary directly to normal Git history. If you upload it to YouTube, you can instead add the public video URL here.

## Documentation

- [`docs/project_report.pdf`](docs/project_report.pdf) — project report describing the architecture, sampling, FIR filter bank, PWM output, and board interface.
- [`docs/verilog_source_reference.docx`](docs/verilog_source_reference.docx) — original Word document from which the RTL and testbench files were separated.
- [`docs/PROJECT_STATUS.md`](docs/PROJECT_STATUS.md) — list of source assets still needed for a reproducible Vivado build.

## Acknowledgements

We would like to sincerely thank **Prof. Yash Agrawal** for his mentorship, 
guidance, and valuable feedback throughout this project. His support played 
an important role in the design and implementation of this FPGA-based 
three-band audio equalizer.

## Contributors

- Yash Judal
- Palash Sachdev

## License

No license has been specified yet. Add a `LICENSE` file if you want others to have explicit permission to use, modify, and distribute this project.
