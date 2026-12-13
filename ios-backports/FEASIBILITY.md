# iPhone selected backports and rendering feasibility — 2026-12-13 KST

## Delivered IPA
- Build commit: af0b80d02628a4db4c25392b03aca67cde7f0d23, feature/ios-unsigned-build.
- Authoritative integrated patch/probe: 93021cf6dfd745a85b5fe5301cbe8950313874fe.
- Successful final run: https://github.com/ajellia81-cmd/pt-pc/actions/runs/49104668212
- Artifact: https://github.com/ajellia81-cmd/pt-pc/actions/runs/49104668212/artifacts/16672149204
- Artifact ZIP bytes: 83334855; expires 2026-12-20 20:53:44 KST.
- IPA SHA-256: 995c25c520898831db2536fd0ecbdbf05513018816282fb8dbd2d31701ecfdf9.
- Unsigned engine-only IPA; public stock PC icon; all loops/museum unlocked. No game packages, extracted game assets or private icon.
- CI passed ARM64 compilation/shaders, actual finish-save method regression, asynchronous microphone lifecycle (iOS and host), 870 Korean menu entries/27 subtitle entries/85 cues, 109 lines' left alignment, Korean Medium/Light weights, clean outline and ff/fi/fl/ffi/ffl ligatures, engine-only packaging allowlist. Physical gameplay remains untested.
- Selected gameplay/street lighting/exposure/save/museum fixes, conservative ending mesh eviction (shared textures retained), bounded asynchronous uploads, pipeline warmup/cache and optional captions/voice button/FPS/gamepad sensitivity. Preserve existing iOS audio/haptics/menu/input/exit behavior.
- Run 23 was an earlier successful compile validation. Deliver run 24, which includes v1.1.1 persisted f000 resume floor and old missed-finish recovery.
- HDR overhaul, MetalFX upscaling/frame generation and Survive the Night are absent from this IPA.

## Static feasibility review, no feature implementation
Compared current iPhone v1.0.1+iPad patch renderer against original pt-pc v1.0.8 (3b1392a) MetalFX/HDR sources and official Apple documentation. Findings are engineering inferences; no on-device support/performance result.

1. MetalFX temporal upscaling: recommended first. Apple's descriptor supports iOS 16+, subject to supportsDevice. Original implementation already exports MoltenVK MTLTextures with VK_EXT_metal_objects and synchronizes separate Metal/Vulkan submits using shared events and timeline semaphores. No complete native Metal renderer rewrite is inherently required. Current iPhone source lacks this backend/extension hookup; add iOS Objective-C++ framework linkage, iOS availability guards, texture usage/export, render-pass split, depth/motion/exposure/history wiring. Preserve ending resolution limit, UI/subtitle pass and GPU-idle teardown. Measure ghosting, loading, heat/memory and actual frame time.
2. HDR overhaul: feasible candidate, recommended after upscaler or as a separate isolated branch. iOS supports EDR through CAMetalLayer; current iPhone output has no explicit EDR setup. Port grading/output changes together with supported swapchain format/color space and layer configuration, dynamic display headroom and SDR fallback. Validate dark indoor/street transitions, game brightness setting, black level, UI/subtitle white and LiveContainer lifecycle. Existing floating-point internal render targets do not establish HDR display output. Windows DX12 HDR APIs do not port directly.
3. MetalFX frame interpolation: conditionally feasible, last priority. Apple's API is iOS 26+, and supportsDevice is mandatory. Original backend is compiled behind __MAC_OS_X_VERSION_MAX_ALLOWED and uses @available(macOS 26.0,*), so copying it unchanged would omit the iOS factory or mis-handle availability. Port availability/framework linkage plus generated-frame renderer hooks, two-frame color/depth/motion inputs, HUD/subtitle composition and presentation pacing. Original path expects an upscaler. Extra targets and scheduling can conflict with ending memory protection and background/LiveContainer teardown. Check true rendered/presented rates and input latency; do not promise 120 Hz from API availability.

Sources:
- Original temporal and interpolation backend: https://github.com/LoreanXavier/pt-pc/blob/3b1392a/src/engine/render/upscale/metalfx_backend.mm
- macOS build hookup: https://github.com/LoreanXavier/pt-pc/blob/3b1392a/cmake/MacOS.cmake
- HDR output selection: https://github.com/LoreanXavier/pt-pc/blob/3b1392a/src/engine/render/hdr_output.h
- https://developer.apple.com/documentation/metalfx/mtlfxtemporalscalerdescriptor/supportsdevice(_:).md
- https://developer.apple.com/documentation/metalfx/mtlfxframeinterpolatordescriptor/supportsdevice(_:).md
- https://developer.apple.com/videos/play/wwdc2025/211/
- https://developer.apple.com/videos/play/wwdc2022/10113/
- https://developer.apple.com/documentation/metal/performing-your-own-tone-mapping.md

No HDR/MetalFX implementation/build was started. Further work needs a separately authorized implementation scope and on-device support/visual/performance checks. Separate upstream-release-monitor remains disabled_manually; no schedule or new conversation was created.
