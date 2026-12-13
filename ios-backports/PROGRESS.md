# Completed selected iPhone backports

Final build af0b80d02628a4db4c25392b03aca67cde7f0d23 succeeded: https://github.com/ajellia81-cmd/pt-pc/actions/runs/49104668212 . Deliver artifact 16672149204, expiring 2026-12-20 20:53:44 KST. Final patch/probe pinned at 93021cf6dfd745a85b5fe5301cbe8950313874fe; baseline was stable 487af1e with buberlo/pt-ipad e32dc7f and PC v1.0.1 plus iPad patches. This new IPA awaits user physical confirmation before becoming their accepted stable baseline.

See FEASIBILITY.md for exact artifact, SHA-256, validation, applied scope and completed static review of HDR/MetalFX. CI passed ARM64 and shaders, finish-save recovery regression, mic lifecycle, 870 Korean menu entries, 27 subtitles/85 cues, 109 aligned lines, ligatures/outline and engine-only payload. No physical gameplay claim. Public stock PC icon only; no game data/private icon. Loops/museum remain unlocked.

HDR overhaul, MetalFX upscaling/frame generation and Survive the Night were excluded. Subsequent static review finds upscaling first, HDR next and interpolation last as conditional candidates; no feature implementation started. Separate monitor disabled_manually, no new automation/conversation.
