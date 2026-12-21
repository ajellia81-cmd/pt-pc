Test build: https://github.com/ajellia81-cmd/pt-pc/actions/runs/50596332332 / 16e4bf595c31fe7c86ff2d88bfca7080eb4baf6f. Source patches pinned at f9ae057183dfa515549529641353cfda73d7068a on top of hallway build 50594837813. Base assets, game logic, sound, microphone, saves and controller mappings are unchanged.

Temporal MetalFX: MIT v1.0.8 backend adapted to the iOS Vulkan render pass. Queries the exported Metal device, validates formats/usages, sequences Vulkan and Metal through timeline semaphores and resumes the Vulkan pass. Off by default. Reverts to original resolution after backend/dispatch/resource failure. GPU failure after submission may affect the current frame before recovery. No claim of successful device execution.

HDR: opt-in EDR output, default SDR. Requires FP16 extended-linear sRGB swapchain support plus screen potential EDR headroom. Highlight reconstruction uses scene-linear excess alongside original grading. Restart required for pipeline format switch. Peak output is limited by current EDR headroom. The original desktop grading implementation was not transplanted wholesale. HDR mode currently has no 8-bit in-app screenshot path. Visual correctness and UI brightness require physical validation.

Test separately on iPhone 18 Pro Max: baseline both off; MetalFX on and HDR off (check actual scale, HUD clarity, black/geometry artifacts, frame timing, camera cut, launch/exit and off fallback); HDR on and MetalFX off (restart, compare brightness/white text, hallway highlights, background/foreground, check SDR restart); then both on. Compare hallway changes only against the hallway-only package. No on-device performance or capability test performed.

Frame interpolation is excluded. MoltenVK's current second acquire does not guarantee an immediately available image even at timeout 0. A separately verified presentation scheduler must ensure the real frame never waits behind its generated neighbor. Any future implementation must keep logic ticks unchanged and report rendered, generated and actual presented rates separately. The standalone capability probe does not prove these runtime properties.

CI result: succeeded on 2026-12-20. Artifact: https://github.com/ajellia81-cmd/pt-pc/actions/runs/50596332332/artifacts/17354357003 (expires 2026-12-27 16:37 KST). PT-iPhone-unsigned.ipa SHA-256: `314b7c0095f3de993593736de8fdd95e8822ac6df0490864e892d92cf79c5630`. ARM64 app and shaders built; Korean layout had zero failures (876 menu entries and 27 subtitle keys); microphone/audio lifecycle, save regression, Start/Select source checks, and public package resource allowlist passed. This does not validate MetalFX dispatch, HDR output, or play behavior on a physical device.

## 30-to-60 FPS game integration

The user reports no checkerboard jitter in the full-size 30-to-60 probe. At 2868×1320 it displayed ~29.3 FPS off and ~59 FPS on; 232 real and 228 generated frames had positive presentation timestamps. This is an isolated probe result.

Experimental game option is off by default and takes effect after restart. It uses a separate Metal display layer with 60 Hz preferred, no second Vulkan acquire, a bounded Vulkan-to-Metal texture ring, readiness polled via timeline semaphore, and post-interpolation HUD/subtitle composition. At display time it drops not-ready or stale midpoints, prioritizing real frames and keeping simulation dt unchanged. Existing render dimensions and EDR mode are preserved; full-rate observations are only meaningful with stable real input. Plain present lets CAMetalDisplayLink set timing. Unsupported hardware and a failed display path fall back to the original path.

On an iPhone 18 Pro Max, compare off vs on in the same playable scene, separately for SDR and HDR and with upscale off/on; log actual real/midpoint/lost counts, watch cadence and subtitle outlines, and check menu, background plus resume, camera cuts and ending. A compiled IPA is not proof of live gameplay performance. User trace files are not committed.

## Fullscreen transition recovery

Device log for game build 50735956860: the frame generation path opened at 0.601s, then the first fullscreen surface change at 1.219s caused the renderer to close it and fall back at 1.221s. Actual display was later about 30 FPS with the 30 render cap. HDR EDR and MetalFX temporal upscaling (1912x880 to 2868x1320) initialized on the restored path. The private device log was not uploaded.

Fix: distinguish resize from runtime failure, reopen after swapchain rebuild, and retain the reopen request across temporary zero-size surfaces. Runtime failures still fall back. Workflow run 50785368480. On device, verify reinitialization at fullscreen startup, positive real and midpoint counts in a playable corridor, and HDR/SDR plus temporal upscaling separately.

## Linked frame generation and FPS settings

The prior iPhone run retained the MetalFX presenter after settings edits, so its 30 FPS source cap overrode a 60 FPS selection. The old status line printed a desktop configuration field, not the active iPhone presenter. The new mode links saved ON to 60, forces OFF when choosing 30, and applies changes on the next presenting frame. Native FPS pacing no longer inherits the 30 FPS deadline when the presenter closes. Startup and fullscreen rebuild open from the current request; a failure restores native presentation. A bounded source lookahead gives interpolation time to finish before its optional slot. The game counter is labeled render FPS while generation is active; presentation counts remain measured separately in the log.

Clean-baseline patch application and host checks for ON/60, OFF/60, 30/OFF and restart migration passed. One new build: https://github.com/ajellia81-cmd/pt-pc/actions/runs/50831333548 using standard macOS 15 ARM64 and Xcode 26.3. Device acceptance still requires testing all three selections, OFF/60 recovery, restart/fullscreen, and actual real/midpoint cadence with HDR and temporal upscaling.
