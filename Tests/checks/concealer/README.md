# `concealer`

**Checks:** what fills a device's microphone where a packet came too late or never (`Sources/SillAudio/Concealer.swift`, docs/iphone-mic-camera-plan.md): a voice's period found, a steady tone going on without a break, the run fading to nothing over 30 ms, the packet after it blended in with no dip or click, silence when there is nothing to repeat, and that sound played again starts a new run

**Compiles:** `Sources/SillAudio/AudioPlayout.swift` and `Concealer.swift` (Foundation only) with `main.swift`
