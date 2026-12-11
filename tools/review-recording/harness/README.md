# Offline harness for the review-recording driver

The driver (`../ReviewRecordingUITests.swift`) keeps all screen recognition between `// MARK: VISION BEGIN` and `// MARK: VISION END`.
`build.sh` extracts that exact block and compiles it with the Linux Swift toolchain (`run_main.swift` prints the classification,
button positions, RELOAD state and bird detection for every frame of a 67x145 RGBA dump). Python scores the output.

* `build_data2.py` – dumps frames from the recordings (b6, b7, b9, b10, b11; paths are the box paths used while developing) as a
  67x145 grid, box-average (`d2_box.bin`) and nearest (`d2_nn.bin`) sampling, plus hi-res bird boxes / RELOAD colours for gameplay.
  Labels come from the segment table in `seg.py` (hand labelled from contact sheets; edges checked frame by frame).
* `score2.py` – screen classifier + button-finder accuracy. `robust.py` – same under vertical shifts / colour jitter.
* `aim.py`, `aim_sweep.py` – detection vs hi-res truth and aim replay (tap lands within 10 pt of the sprite box = hit).
* `results_*.txt` – the numbers from the last run. The frame dumps are not committed (large).
