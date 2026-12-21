# Frame presentation experiment (no game data)

This test is separate from the P.T. IPA. It runs synthetic color, motion, and depth through MetalFX and uses only drawables handed to it by CAMetalDisplayLink. In particular, it never makes a second Vulkan swapchain acquisition or waits for MetalFX on the presentation queue. At high refresh, alternate slots are reserved for real frames even when generation is disabled. An optional midpoint must be ready by its slot's deadline, otherwise the display repeats its last frame. At low refresh, all slots are reserved for real frames. A GPU completion is counted separately from an actual display callback. The toggle and app suspension invalidate pending work.

Device check on iPhone 18 Pro Max (iOS 27): launch, observe actual real and generated rates with the toggle off/on, watch the moving square for skipped or corrupted frames, and check after backgrounding. An approximately 60 real + 60 generated result is the target, not an assumed result. Settings or OS scheduling can restrict ProMotion. Keep the original engine logic tick independent from display cadence in any integration.

Game integration still requires render resource lifetime across Vulkan and Metal, timeline synchronization without presentation waits, camera cut resets, UI composition outside interpolation, EDR format and pacing tests, and a working return to the original swapchain. This test uses small synthetic SDR textures, not the game or HDR. Passing a compile does not prove MetalFX runs on the phone.

## P.T. integration checkpoint

Baseline: unsigned MetalFX/HDR IPA from run 50596332332. The game continues to cap real frames at its existing 30/60 FPS settings. Do not double the tick or feed the generated-frame count to the game clock. Port the continuous display callback only after measuring its real/midpoint presentation rates with rendering lag and after foreground resume.

Engine path to implement after the display test: a bounded ring of exported offscreen textures (previous/current color, depth and motion, separate unwarped UI). Tag each with the render sequence and resource generation. Transfer ownership after the Vulkan submission has completed, recycle after GPU completion, and drop stale results on cuts, resize and backgrounding. Do not reuse the existing shared final_ target as cross-frame history. If the Metal presentation path owns the CAMetalLayer, the Vulkan swapchain cannot keep acquiring from the same layer; toggling off must restore its original ownership. HDR needs a separately checked FP16 extended-linear output. Verify actual presented rates, including when the game cannot maintain its 60 FPS render cap. Keep subtitles, menus and pre-rendered sequences out of the motion warp.

## First instrumented iPhone test and follow-up

Tester reports no stationary checkerboard jitter in Off, Precomputed, or MetalFX. The exported trace contained only a 7.12 s MetalFX window: 855 display callbacks (median 8.333 ms), 427 real and 428 midpoint drawable submissions, all GPU draws complete. Of the received presentation callbacks, 427 midpoints reported positive, on-target timestamps (~60/s) and all 427 real callbacks reported zero. No app-level skip events were present. Median main-queue handoff after MetalFX GPU end was 0.17 ms; midpoint readiness preceded submission by 6.85 ms. No evidence of actual 60+60 presentation yet. The raw tester trace is private and is not committed.

Follow-up: `Raw 120` submits a distinct precomputed image per display callback without the alternating scheduler or any MetalFX work. Compare Latency 1 vs 2 in Raw 120; then use the better setting in Precomputed and MetalFX. Trace captures CPU deadline margin and Metal scheduling, and retains multiple modes. Use Share trace immediately after capturing the four intervals. Preserve the original game until both frame kinds have valid, interleaved presentation timestamps at the intended rate.

## Raw 120 test: real device

No interpolation in either Raw run. Latency 1: 1013 submissions and GPU completions, 578 positive timestamps, 432 zero timestamps, 3 callbacks outside the capture; 68.6 displayed FPS. Latency 2: 986/986, 554 positive, 429 zero, 3 outside the capture; 67.6 displayed FPS. Both submitted about 120 FPS with median ~8.2 ms deadline margin, no app-level skips, and a strong alternating pattern in dropped slots. Raising latency alone does not resolve this; MetalFX generation is not required to reproduce it. Do not merge with the game.

Next probe (run 50699310149): use Raw 120 at Latency 1, and sample Direct, Queued, Small and Small Q for 5 seconds each. Direct is the baseline; Queued uses the command buffer's untimed presentation; Small reduces drawable size with direct presentation; Small Q combines both. Share the trace after all four windows. These changes do not affect the game.

## Device resolution ladder and actual MetalFX presentation

2026-12-21, probe run 50700022809. At Latency 1, Raw 120 measured 76.6, 69.2, 68.3, 68.5, 68.8 and 119.9 displayed FPS at 100%, 83%, 67%, 50%, 33% and 17% respectively. The earlier Direct/Queued comparison measured about 70 FPS at 2868×1320 and 119.9 at 478×220 with either presentation call.

At 478×220, Precomputed showed 119.88 FPS (59.94 real and 59.94 midpoint); MetalFX showed 119.76 FPS (59.88 real and 59.88 generated) over 8.5 seconds. The MetalFX trace has 508 real and 508 generated positive presentation timestamps, strict alternation, no zero timestamps among completed callbacks and no app skips. One display interval was 25 ms. There were 1019 submissions and 1016 presentation callbacks by the end of the capture. Compare scanout timestamps, not GPU totals; the original private CSV is not committed.

Probe criterion for cadence is met at this output size only. No claim of native/usable resolution performance or game integration: no game code changed, and visual confirmation of the displayed MetalFX run at this resolution is separate from the trace.
