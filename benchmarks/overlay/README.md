# Retained overlay during a main-thread stall

Run on a visible macOS display with Reduce Motion off to observe interpolation.

```sh
tools/with-odin python3 packages/platform/macos/build.py run benchmarks/overlay -define:CNC_GPU_SMOKE=true -keep-executable -out:build/overlay-demo
```

The first submission builds an image. The second moves its center from
60 to 380 pt over 400 ms. The callback stays on the main thread for roughly
550 ms, sleeping between 12 samples without pumping the event loop.
The executable checks for one image build and two submissions.

In the [recorded run](blocked.csv) the presentation layer reached 198.008 pt
at 183.978 ms and 380 pt at 414.620 ms. This samples Core Animation's
interpolated position. It cannot establish display scanout or responsiveness
to input during the stall. Reduce Motion skips the intermediate positions.
