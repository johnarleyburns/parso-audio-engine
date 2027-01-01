# Changelog

All notable changes are documented here. Format: Keep a Changelog; scheme: SemVer.
The public API reached **1.0.0** after validation by the first real integrations
(see docs/SPEC.md §17). The current release is `1.6.3`.

## [Unreleased]

## [1.6.3] - 2027-01-01
### Added
- `CachingResourceLoaderConfig.reconnectDelays` and `StreamReconnectPolicy`.
- `SparseCacheStore.discardStreamedCopy(for:)`, so an app can drop a damaged streamed file and
  fetch it again. Offline (durable) entries are never touched.
### Fixed
- `CachingResourceLoader` reconnects when the connection drops, times out, or the server answers
  408/429/5xx, continuing from the last byte received. Previously one drop failed the player item.
  Waits between attempts add up to about 30 seconds per outage, or 1.5 seconds if nothing has arrived yet.
- Bytes received before a drop are now recorded as cached instead of being downloaded again.
- Bytes that never reached the disk (full disk, or a loader already shut down) are no longer
  recorded as cached, which left holes that played back as undecodable audio.
- A download still running when its cache entry is removed can no longer mark the new, empty file
  as filled.

## [1.6.2] - 2026-11-28
### Fixed
- `CachingResourceLoader.shutdown()` is now final for the cache write handle: writes are serialized
  with shutdown and become no-ops afterwards. Previously a serve flush that landed after shutdown
  wrote through a closed `FileHandle`, raising an uncatchable Objective-C exception (TestFlight
  SIGABRT during remote-sparse indexing, Platterhead build 1046).

## [1.6.1] - 2026-11-16
### Fixed
- `CoreMLSemanticModel` (CLAP audio/text embedding) cached its loaded `MLModel` indefinitely
  with no invalidation path. Real report via Tonearm: once one GPU-backed ML Program prediction
  failed with CoreML's generic "Unable to compute the asynchronous prediction using ML Program"
  error (GPU/ML-Program resource loss after backgrounding, thermal throttling, or memory
  pressure can all trigger it), every subsequent `embedAudio`/`embedText` call on that same
  cached model failed identically for the rest of the process's lifetime — 1000+ tracks failing
  in one indexing run, not a handful of bad tracks. `embedText`/`embedAudio` now discard the
  cached model on any prediction failure, so the next call reloads a fresh `MLModel` instead of
  permanently repeating the same failure. `predict(...)` stays `static` (not actor-isolated) as
  before — the fix lives at the two actor-isolated call sites, not inside it, since making it an
  instance method would let a non-Sendable `MLFeatureProvider` result cross back into the actor
  (caught by Swift 6 strict concurrency during this fix's own CI verification).
### CI
- `build-test-macos`/`build-watchos`/`build-ios` requested the now-retired `macos-14` runner
  image (GitHub retired macOS 14 from Actions on 2026-11-02); switched to `xcode-27`, the label
  already used successfully elsewhere in this repo and in Tonearm's CI.
- `build-test-macos` had six steps that are genuinely Linux/portability concerns (script/
  whitespace validation, the SPDX copyleft guard, the native CMake/ctest build, and a portable-
  Swift smoke compiled with a bare `swift-actions/setup-swift` toolchain) duplicated or misplaced
  from `build-native-linux`; the portable-Swift-smoke step actively failed on macOS ("no such
  module 'Foundation'" — a standalone swift.org toolchain with no Apple SDK configured). Moved
  into `build-native-linux`, where they already partly lived and where the environment actually
  supports them.
- `parso-blend` (an `executableTarget` in the root `Package.swift`) hit the exact problem
  `docs/UNIFICATION_PLAN.md` §4c already diagnosed and fixed for `ParsoAcceptanceArtifacts`/
  `ParsoStemsAcceptance`/`ParsoClapAcceptance`: watchOS has no CLI executables to link, so the
  root package's whole-package scheme could never build for a watch destination while any
  executable target lived there. Moved to `Tools/ParsoBlend/`, matching the established
  `Tools/AcceptanceArtifacts/` pattern.

## [1.6.0] - 2026-11-05
### Added
- `LeanAnalysis`, a trimmed sibling of `FullAnalysis` for callers that only need bpm, beatgrid,
  key, and energy — the facts a BPM/Camelot-compatible next-track picker needs. Shares its exact
  computation with `FullAnalysis` (both call the newly-factored-out `FullAnalysis.musicalCore`),
  so the two can never silently drift apart. Skips `FullAnalysis`'s loudness measurement,
  phrase/structure segmentation, and waveform pyramid — the three most expensive stages, none of
  which a next-track picker reads.

## [1.5.1] - 2026-11-04
### Fixed
- `pe_render_monitor` (the cue/monitor bus `renderMonitor` calls) read each playing deck's
  `position` as a single frozen value for an entire render block instead of stepping through it
  one frame at a time the way `pe_render`'s `renderChunk` does — every sample in a block was
  identical, jumping to a different held value on the next block. Harmless as long as this bus
  only ever fed a genuinely separate headphone output blended faintly against real content, but
  audible as loud stepped/static noise once `MasterOutputRoute.splitLeft`/`.splitRight` (1.5.0)
  made it the *entire* signal in one ear on a single-output device. Fixed by stepping a per-deck,
  call-local preview position forward each frame (plain forward/reverse at tempo × motor level,
  the same increment `renderChunk` uses) without writing it back to the deck's real `position` —
  `pe_render` remains the sole authority for that, so nothing double-advances. Regression test:
  `Phase6bTests.monitorBusAdvancesThroughConsecutiveSamplesRatherThanFreezingOnOne`.

## [1.5.0] - 2026-11-03
### Added
- `DJEngine.masterOutputRoute` (`MasterOutputRoute`: `.stereo`/`.splitLeft`/`.splitRight`) — a
  single-output "split cue" mode for devices with no separate headphone/monitor bus (e.g. iPhone).
  When non-`.stereo`, the owned/external render path mono-sums `pe_render`'s master bus and
  `pe_render_monitor`'s cue/PFL bus and places one on each output channel, so a DJ wearing ordinary
  stereo headphones can cue the PFL-selected deck in one ear while hearing the live master in the
  other. `.stereo` (the default) is byte-for-byte the prior single-`pe_render` passthrough — no
  behavior change for existing callers. No C/DSP changes — this composes the two already-exposed,
  already-tested `pe_render`/`pe_render_monitor` entry points entirely in the Swift render block,
  with a lock-free flag and fixed-size scratch buffers (no allocation on the real-time path).

## [1.2.1] - 2026-09-20
### Added
- Tier-aware sparse-cache accounting for separately reporting evictable streaming
  bytes and durable/offline bytes.
- Explicit APIs to clear only evictable entries or only durable entries.

### Fixed
- Downstream consumers can safely remove cache tiers without reaching into the
  store's private removal implementation.

## [1.2.0] - 2026-09-16
### Added
- Versioned portable analysis persistence, staged/cancellable analysis, and phrase-local descriptors.
- Deterministic phrase-aware TransitionPlanner with explainable clash metrics and score breakdowns.
- Sample-clock SmartFader recipes, explicit transition techniques, offline previews, and host-owned audio integration.
- Lightweight Transition Lab profile, Codable preparation snapshots, semantic similarity helpers, and Platterhead contract APIs.

### Changed
- Existing 1.1.1 SmartFader entry points now delegate to the frame-clock scheduler; no model weights ship.

### Accepted
- Maintainer human listening review passed for the Platterhead transition preview pack,
  including gradual crossfader, SmartFader, drop-bass, and beatmatching previews on
  2026-09-16.
- Native CMake/CTest passed 21/21, Python binding tests passed 27/27, and JavaScript
  binding tests passed 5/5 on Linux. Apple Swift, iOS, watchOS, Android, Windows, and
  C# gates remain covered by the release CI matrix.

## [1.1.1] - 2026-09-16
### Added
- Complete portable turntablism control coverage for baby, scribble, drag, forward/backward,
  chirp, flare, orbit, transform, crab, tear, twiddle, boomerang, platter pitch bend,
  motor-off, hydroplane, tone-play, beat-juggling, and phasing/flanging scenarios.
- Reusable `ScratchBank` patterns with editing, recording, playback, technique recognition,
  mobile platter-touch lifecycle, and four-point Hermite scratch interpolation.
- Real-music turntablism acceptance artifacts using hip-hop/disco material, with an optional
  Linux Pocket TTS guide generator for human review.

### Changed
- Refined scratch motion, fader-cut ramps, explicit one-/two-click flare patterns, Orbit
  topology, and captured touch modes to keep the scratch sound continuous and musical.
- Added per-technique API recipes and mobile gesture guidance in `docs/turntablism-api.md`,
  linked from the README.

### Accepted
- Maintainer human listening review passed for all source and optional TTS-guided Linux
  turntablism scenarios on 2026-09-16, including scratch combinations, beat juggling, and
  phasing/flanging. Windows and Android physical-device tests remain out of scope because the
  required hardware is unavailable; DVS/timecode is a documented non-goal.

### Fixed
- Resolve Swift analysis pitches between FFT bins and preserve full-register chord evidence,
  correcting bass-bin and chord-inversion key errors. Bound the tempo preference and refine
  autocorrelation periods to avoid prior-driven tempo-family errors and coarse-frame BPM bias;
  use amplitude-domain rhythmic evidence so downbeat accents do not force half-time estimates.
- Split the native C++ API and engine translation units so the public API builds cleanly with
  subobject-linkage warnings treated as errors.
- Align CMake, Python, JavaScript, Android, CI, documentation, and fixture-download metadata on
  the `1.1.1` release candidate.
- Record the maintainer-confirmed Swift two-app and Linux desktop acceptance scope, with Windows and
  Android hardware gates explicitly unavailable rather than implied to be validated.

## [1.1.0] - 2026-09-12
### Added
- **CDJ-3000 / DJM-A9 parity** (`docs/CDJ3000-parity-research.md`, branch
  `cdj3000-parity`): the DJ engine steps up from the DDJ-FLX4 target to the
  pro-booth tier.
  - **4 decks / 4 channels.** `CParsoEngine` is `PE_MAX_DECKS`-wide;
    `DJEngine`/`HeadlessDJEngine` take `deckCount: Int = 4` and expose
    `decks: [Deck]` / `Mixer.channels: [Channel]` (+ `deckA…deckD` /
    `channelA…channelD` aliases). 2-deck output is byte-preserved.
  - **`MasterClock`** value type + `setExternalClock` / `clearExternalClock`
    (app-bridged, e.g. Ableton Link); `Deck.quantizeJumps` fires cue / hot-cue /
    beat-jump actions on the next (master-relative) grid line.
  - **Key Sync** (`Deck.keySync(to:)`, `soundingKey`, `DJEngine.masterKey`),
    **reverse + Slip Reverse**, **Vinyl Speed Adjust** (`brakeTime` / `spinUpTime`).
  - Mixer pro tier: per-channel `FaderCurve`, master isolator, booth output
    (`pe_render_booth` / `renderBooth`), RT insert seam (`RealtimeInsert` +
    `Mixer.setInsert(_:at:)`), mic strip (2-band EQ / talkover / FX send),
    Split Cue, peak-hold metering.
  - Beat FX: 20 kinds (Ping Pong / Mobius / Triplet Filter+Roll / Enigma /
    Shimmer added), each with real per-sample DSP (SVF, allpass phaser, gate,
    beat-latched roll, Schroeder reverb, …); X-Pad; FX-send band limit.
    Sound Color FX parameter knob + Center Lock.
  - Player extras: hot-cue banks, fade-in cue points, Auto Cue level, arbitrary
    `loopResize`, `emergencyHold`.
  - Reverb: `pd_fdnverb` (8-line feedback delay network) and `pd_conv`
    (partitioned-FFT convolution running real IRs) on the master reverb send —
    `MasterOut.reverbMode` / `DJEngine.loadReverbImpulseResponse`.
  - `SmartCFX` and the full timed `SmartFader` transition implemented (were
    data-only shells); `Sampler` one-shot / loop / gate modes + per-slot and
    master gain wired to the engine.
  - CC0/CC-BY built-in sample & IR sourcing: `SampleLibrary/manifest.json`,
    `scripts/download-samples.sh`, `SAMPLES-NOTICE.md` (fetched, not committed).
- Initial repository scaffold: three SPM library products (ParsoAudioCore, ParsoAudioAnalysis, ParsoDJEngine).

### Changed (cdj3000-parity, 1.0.0 source-compat notes)
- `DJEngine.init` / `HeadlessDJEngine.init` gain `deckCount: Int = 4` (defaulted).
  `deckA`/`deckB`/`channelA`/`channelB` are now computed aliases over
  `decks`/`channels` — same instances, source-compatible.
- `EngineStats` gains `deck{EffectiveBPM,BeatPhase,Synced}All: [T]` fields; a
  caller using its memberwise initializer directly must add them (the struct is
  normally engine-produced).
- `BeatFXUnit.Kind` and `SmartFader.Tail` gain cases (additive); the reverb send
  is fully dry / bit-transparent by default.
- Full engineering specification (docs/SPEC.md), FLX4 feature target (docs/FLX4-feature-inventory.md), sourcing map (docs/audio-library-sourcing.md).
- Extensive test suite (synthetic + real Creative Commons fixtures) as executable specification.
- Decode support scope: FLAC (libFLAC), Ogg Vorbis (Xiph libvorbisfile), Opus (libopus/libopusfile), plus Apple-native MP3/AAC/ALAC/WAV/AIFF/CAF.
- Fixtures pipeline for Creative Commons House / disco / hip-hop tracks (download only; library decodes natively).
