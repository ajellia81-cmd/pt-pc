# iPhone selected backports

Approved 2026-12-13: produce unsigned IPA preserving the verified 487af1e iPhone build, Korean UI/subtitles/Noto Sans KR, input/menu flow, iOS option filtering, asynchronous microphone and stable audio session/haptics, deferred street return and LiveContainer exit. Exclude Survive the Night, HDR overhaul, MetalFX upscale and frame generation. After delivering IPA, assess those three rendering features separately; do not implement them yet.

Baseline: buberlo/pt-ipad e32dc7fd426c22431197e29678e9dfcb5ccc2e17, pinned pt-pc v1.0.1 5c6307886f4470d8391bf49445a7c9124ea9d623 plus its 18 patches, then the existing build-ios-unsigned.yml configuration.

Select upstream gameplay, street lighting, robust PS4 exposure metering, resource upload/warmup/cache, ending memory ownership, safe camera handback, visual/audio fidelity, museum navigation/transcripts, finish persistence, input and diagnostics fixes. Optional approved controls: voice trigger button, sound captions, FPS counter.

Implementation was begun in scratch, then workspace maintenance removed the uncommitted files before remote persistence. No new build has run. Reconstruct from the baseline; commit reviewed source-only patches and tests here before editing the build workflow. This work branch intentionally does not match the existing Actions push filter. Never publish game packages, extracted assets, private icons, credentials or signed apps. Public stock PC icon remains authorized. Preserve accurate provenance and licenses. Compilation does not prove physical gameplay.
