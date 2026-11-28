# parso-audio-engine 1.2.0 — Platterhead Release Handoff
## Luna-class autonomous implementation + release directive

**Status:** implementation-ready.  
**Target release:** `1.2.0`  
**Repository:** `johnarleyburns/parso-audio-engine`  
**Required baseline:** tag `1.1.1`, commit `f2bd19e71fdf1ac4ece346fbd483913ee1bc7b72`  
**Prepared:** 2026-09-16  
**Primary consumer:** Platterhead / Transition Lab in the Parso owned-library audio player  
**Primary platform for new 1.2 behavior:** Swift 6 / iOS 17+  
**Compatibility requirement:** all existing 1.1.1 Swift, C/C++, Python, JavaScript, C#, Android, watchOS and native CI gates remain green.

---

# 0. Agent directive — read this first

You are the implementation and release agent for **parso-audio-engine 1.2.0**.

Your task is not to redesign Platterhead, research competing DJ applications, or expand the engine toward unrelated DJ features. The product decisions are settled. Implement the exact upstream capabilities in this document, preserve the existing public API wherever possible, validate them against deterministic tests and real audio, update package/binding versions, update documentation, and prepare and publish the `1.2.0` release.

The reason for this release is specific:

> Platterhead needs parso-audio-engine to turn its existing local audio analysis and two-deck DJ engine into a focused, phrase-aware **Transition Lab / Set Practice** workflow: analyze two owned tracks, recommend explainable transition points and techniques, audition the transition safely on-phone, practice it manually, persist preparation state, and return cleanly to the host app.

The application must not need to duplicate beat/key/phrase analysis, transition scoring, SmartFader timing, preview rendering, or DJ-session state handling.

## Operating behavior for a Luna-class agent

1. **Do not perform product research.** Everything required for 1.2.0 is in this handoff and the existing repo.
2. Start from `1.1.1` / `f2bd19e7...`. Before writing code:
   - read `AGENTS.md`;
   - read `docs/SPEC.md`;
   - read `README.md`;
   - inspect the existing implementations named below;
   - run the baseline test suite.
3. Respect the existing `AGENTS.md` operating loop and `current_status.md` protocol.
4. Work in small, green commits. Do not accumulate the entire release into one unverified change.
5. **Never weaken an existing test to make 1.2 green.**
6. **Never add GPL/LGPL/AGPL dependencies.**
7. **Do not bundle model weights.**
8. **Do not create a second semantic-model abstraction if the current `SemanticModel` seam can satisfy the need.**
9. Maintain Swift 6 strict concurrency and all real-time safety rules.
10. If implementation details differ slightly from the pseudocode here because of an existing public type or helper, preserve the *behavioral contract* and document the mapping. Do not re-litigate the product requirement.
11. If a genuine blocker prevents a release gate, record it truthfully. Do not fabricate human listening approval, hardware validation, benchmark data, or fixture ground truth.
12. Release **`1.2.0`**, not `1.2`, `1.2.0-rc`, or `1.3.0`, once all release gates in §18 pass.

---

# 1. Release mission

Version 1.1.1 already provides the majority of the DSP and analysis Platterhead needs:

- `FullAnalysis.run(url:)`;
- BPM and corrected beat-grid analysis;
- corrected key analysis;
- downbeats;
- phrase segmentation;
- phrase labels and phrase energy;
- waveform pyramids;
- loudness;
- 2–4 deck `DJEngine`;
- deterministic `HeadlessDJEngine`;
- master clock and sync telemetry;
- key sync;
- loops and hot cues;
- EQ / filters / crossfader;
- SmartFader;
- SmartCFX and effects;
- recording;
- turntablism controls and `ScratchBank`;
- `ParsoAudioNeural` semantic infrastructure without bundled model weights.

The missing layer is **transition intelligence + host-safe orchestration**.

`1.2.0` must make this possible:

```text
owned local track A
      +
owned local track B
      ↓
versioned/cached analysis
      ↓
phrase-local descriptors
      ↓
transition planner
      ↓
ranked proposals:
  - outgoing phrase anchor
  - incoming phrase anchor
  - duration/bars
  - tempo action
  - key action
  - technique
  - clash metrics
  - confidence/explanation
      ↓
offline preview OR live two-deck audition
      ↓
manual practice / SmartFader reference
      ↓
persistable deck/session preparation state
```

The consumer should be able to implement the feature as orchestration and UI, not as another audio engine.

---

# 2. Definition of done for 1.2.0

The release is complete only when all of the following are true:

1. Two `FullAnalysisResult`s can be passed to a public transition planner.
2. The planner returns deterministic, ranked, explainable transition proposals.
3. Proposals are phrase/downbeat aligned and contain explicit A-out and B-in anchors.
4. Proposals expose clash metrics for bass, harmonic tension, density, transients, and optional semantic/vocal information when available.
5. Phrase analysis exposes local descriptors useful for transition decisions.
6. Full analysis has a stable, versioned, Codable persistence format.
7. Full analysis can run asynchronously with progress events and cancellation.
8. SmartFader automation runs from the **engine/sample clock**, not a display-link clock.
9. SmartFader accepts an explicit scheduled transition recipe anchored to deck positions/master frame.
10. SmartFader exposes deterministic state/progress/completion/cancellation.
11. A transition proposal can be rendered offline through a public preview renderer without taking device-audio ownership.
12. `DJEngine` can be hosted safely by an app that already owns an audio lifecycle.
13. A transition-lab profile can run two decks without activating unnecessary full-booth behavior.
14. Deck/session preparation state can be snapshotted and restored through stable Codable types.
15. Existing semantic-model infrastructure can supply optional text/audio similarity to transition ranking without bundling weights.
16. 1.1.1 source compatibility is maintained for normal callers unless a change is impossible; any unavoidable exception must be documented explicitly.
17. Existing cross-platform CI remains green.
18. The package and bindings are consistently versioned `1.2.0`.
19. README, SPEC, changelog, and release notes document the new workflow.
20. A tagged GitHub release `1.2.0` exists with checksum-bearing source artifact(s), matching the established 1.1.1 release style.

---

# 3. Explicit non-goals

Do **not** expand 1.2.0 into any of the following:

- DVS/timecode;
- a new sampler sequencer;
- additional Beat FX just for this release;
- controller mappings;
- four-deck UI concepts;
- MIDI mapping infrastructure;
- cloud services;
- accounts;
- telemetry;
- bundled CLAP/model weights;
- a new stem-separation backend;
- a new scratch engine;
- automatic DJ set generation across hundreds of tracks;
- user-facing application UI;
- Rekordbox export/import;
- live streaming services;
- DVS hardware support;
- unrelated codec work.

Turntablism added in 1.1.1 remains available. It is not a release driver for 1.2.0.

---

# 4. Existing code to preserve and build on

Before changing anything, inspect these current areas.

## 4.1 Analysis

- `Sources/ParsoAudioAnalysis/FullAnalysis.swift`
- `Sources/ParsoAudioAnalysis/Phrase.swift`
- `Sources/ParsoAudioAnalysis/Energy.swift`
- `Sources/ParsoAudioAnalysis/Key.swift`
- `Sources/ParsoAudioAnalysis/ParsoAudioAnalysis.swift`
- `Sources/ParsoAudioAnalysis/ParsoAudioAnalysisEstimators.swift`

Important current behavior:

- `FullAnalysisResult` carries loudness, BPM, key, beat grid, downbeats, phrases, energy, waveform and hop seconds.
- `Phrase` already has:
  - start/end sample;
  - start beat;
  - length in beats;
  - type;
  - mean energy;
  - confidence.
- `PhraseType` already includes:
  - `intro`
  - `build`
  - `drop`
  - `chorus`
  - `breakdown`
  - `outro`.
- `TrackAnalysis` remains the compatibility facade loaded by `Deck`.

Do not remove or rename these existing fields.

## 4.2 DJ engine

- `Sources/ParsoDJEngine/ParsoDJEngine.swift`
- `Sources/ParsoDJEngine/ScratchPatterns.swift`

Important current behavior:

- `DJEngine` defaults to four decks but accepts `deckCount`.
- `HeadlessDJEngine` exercises the same native DSP path.
- `DJEngine.tickAutomation(elapsed:)` currently drives SmartFader and ScratchBank from host time.
- `HeadlessDJEngine.render(frames:)` already advances time deterministically.
- current SmartFader accepts `performTransition(from:to:over:)`;
- SmartFader does BPM match, blend/EQ automation and optional tail.

1.2 must retain the simple existing SmartFader API as a compatibility convenience, but its implementation must be backed by the new sample-clock scheduler.

## 4.3 Neural / semantic

- `Sources/ParsoAudioNeural/Semantic.swift`
- `Sources/ParsoAudioNeural/HybridRanking.swift`

Important current behavior:

- `SemanticModel` already provides the model seam.
- `CoreMLSemanticModel` accepts caller-owned model URLs.
- `DeterministicFakeSemanticModel` exists for tests.
- `CLAPEmbedder` already wraps `SemanticModel`.
- no model weights are shipped.
- `HybridRanker` already fuses semantic, BPM, key, energy and phrase-length terms.

**Do not add a redundant `AudioEmbeddingProvider` protocol merely because an older plan suggested one.** Extend or adapt the existing semantic abstractions.

---

# 5. Architectural rules for the 1.2 work

## 5.1 Preserve module layering

The existing rule remains authoritative:

> No DJ concept such as deck, crossfader, cue or mixer belongs in `ParsoAudioCore` or `ParsoAudioAnalysis`.

Therefore:

- stable analysis serialization belongs in `ParsoAudioAnalysis`;
- staged analysis belongs in `ParsoAudioAnalysis`;
- phrase-local descriptors belong in `ParsoAudioAnalysis`;
- generic key/energy/spectral math belongs in `ParsoAudioAnalysis`;
- **transition proposal / DJ technique selection belongs in `ParsoDJEngine`**, not `ParsoAudioAnalysis`;
- SmartFader scheduling belongs in `ParsoDJEngine` / `CParsoEngine`;
- preview rendering belongs in `ParsoDJEngine`;
- semantic adapters belong in `ParsoAudioNeural`.

Do not create circular target dependencies.

## 5.2 Keep new APIs additive

1.2.0 is a minor SemVer release.

Preferred rule:

- add new public types/methods;
- keep existing methods;
- implement old APIs in terms of new APIs where possible;
- default new configuration fields so existing initializers compile.

Do not change `public let sampler` or `public let mic` to optionals just to implement the lightweight profile. A transition profile may bypass unused native DSP paths internally while retaining source-compatible Swift objects.

## 5.3 Determinism

Given:

- the same decoded PCM;
- the same analysis schema/algorithm version;
- the same planning intent;
- the same semantic inputs, if any;

the planner must return the same proposal list and scores.

Tie breaks must be explicit and stable.

## 5.4 Real-time safety

Any scheduling data handed to `CParsoEngine` must be preallocated/copied off the render thread.

Inside `pe_render` / `pe_step`:

- no allocation;
- no Swift runtime;
- no locks;
- no IO;
- no logging;
- no clock syscalls;
- no dynamic parsing.

Automation progress is derived from the engine frame counter.

---

# 6. Required feature A — stable portable analysis format

## Goal

Platterhead must be able to analyze a track once, persist it locally, and know whether the cached analysis is still valid after an engine upgrade.

`FullAnalysisResult` is an algorithm result object. It must not become the long-term database/wire format.

## Required new file

Suggested:

`Sources/ParsoAudioAnalysis/PortableAnalysis.swift`

## Required public contract

Implement a stable versioned DTO approximately equivalent to:

```swift
public enum AnalysisSchema {
    public static let currentVersion: Int = 1
    public static let algorithmID: String = "pae-full-analysis-1.2"
}

public struct PortableAnalysisV1: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var algorithmID: String

    public var sourceSampleRate: Double
    public var sourceFrameCount: Int64
    public var analyzedSampleRate: Double
    public var durationSeconds: Double

    public var loudness: PortableLoudness
    public var bpm: Double?
    public var tempoConfidence: Double?
    public var key: PortableKey?

    public var beatSamples: [Int64]
    public var downbeatIndices: [Int]
    public var phrases: [PortablePhrase]
    public var energy: PortableEnergy?
    public var waveform: PortableWaveform?
}

public struct PortableKey: Codable, Sendable, Equatable {
    public enum Mode: String, Codable, Sendable { case major, minor }
    public var tonic: Int
    public var mode: Mode
    public var camelot: String
    public var confidence: Double
}

public struct PortablePhrase: Codable, Sendable, Equatable {
    public var startSample: Int64
    public var endSample: Int64
    public var startBeat: Int
    public var lengthBeats: Int
    public var type: PhraseTypePortable
    public var energy: Float
    public var confidence: Double
    public var descriptors: PhraseLocalDescriptors?
}

public enum PhraseTypePortable: String, Codable, Sendable {
    case intro, build, drop, chorus, breakdown, outro
}
```

Use helper DTOs for loudness, energy, waveform and local descriptors.

### Required conveniences

```swift
extension FullAnalysisResult {
    public func portable(
        sourceSampleRate: Double,
        sourceFrameCount: Int64
    ) -> PortableAnalysisV1
}

extension PortableAnalysisV1 {
    public func fullAnalysisResult() throws -> FullAnalysisResult
}
```

If exact reverse reconstruction of an internal type is not appropriate, expose a public conversion to the minimum analysis representation required by `TransitionPlanner` and `Deck.load`.

Do not silently substitute invalid defaults when decoding corrupt or future schemas.

### Version compatibility

Implement:

```swift
public enum PortableAnalysisError: Error {
    case unsupportedSchema(Int)
    case invalidPayload(String)
}
```

Unknown future schema versions must fail clearly.

## Tests

Add tests for:

- encode/decode round trip;
- stable enum raw values;
- all phrase types;
- nil optional fields;
- corrupt payload rejection;
- future schema rejection;
- conversion from `FullAnalysisResult`;
- deterministic encoded JSON if sorted-key encoding is used for golden fixtures.

Do not require consumers to persist Swift `SIMD` types directly; convert them to portable scalar arrays/structs.

---

# 7. Required feature B — async, staged, cancellable full analysis

## Goal

Platterhead must show honest progress and be able to cancel when a user leaves the analysis screen.

Current `FullAnalysis.run(url:)` remains valid and synchronous.

Add a new async interface.

## Suggested API

```swift
public enum FullAnalysisStage: String, Codable, Sendable {
    case decoding
    case loudness
    case spectral
    case tempo
    case beatGrid
    case key
    case energy
    case structure
    case waveform
    case complete
}

public struct FullAnalysisProgress: Sendable {
    public var stage: FullAnalysisStage
    public var fraction: Double
}

public enum FullAnalysisEvent: Sendable {
    case progress(FullAnalysisProgress)
    case waveform(WaveformPyramid)
    case tempo(Double?)
    case beatGrid(BeatGrid?, downbeats: [Int])
    case key(KeyEstimate?)
    case phrases([Phrase])
    case complete(FullAnalysisResult)
}
```

Provide one of these, preferring the first:

```swift
public static func analyze(url: URL) -> AsyncThrowingStream<FullAnalysisEvent, Error>
```

or:

```swift
public static func analyze(
    url: URL,
    progress: @Sendable @escaping (FullAnalysisEvent) -> Void
) async throws -> FullAnalysisResult
```

The public API must:

- run expensive work off the main actor;
- check `Task.isCancelled` between major stages;
- throw `CancellationError` promptly;
- never publish `complete` after cancellation;
- keep `run(url:)` deterministic and behavior-compatible.

### Important implementation rule

Do not perform the full analysis once and merely fake progress callbacks afterward.

The stages must reflect actual work boundaries.

Where one computation necessarily produces multiple values together, it is fine to emit adjacent events without inventing artificial work.

## Tests

- event order is monotonic and sensible;
- final result equals synchronous `run`;
- cancellation before decode exits;
- cancellation mid-pipeline exits;
- no post-cancellation completion event;
- no main-actor requirement for analysis.

---

# 8. Required feature C — phrase-local descriptors

## Goal

Whole-track BPM/key and mean phrase energy are not enough to decide whether two phrases should overlap.

Add local features computed per phrase.

## Required type

In `ParsoAudioAnalysis`:

```swift
public struct PhraseLocalDescriptors: Codable, Sendable, Equatable {
    /// 0...10 normalized local energy.
    public var energy: Double

    /// 0...1 share of weighted energy below the bass crossover.
    public var bassEnergy: Double

    /// Normalized centroid/brightness 0...1.
    public var brightness: Double

    /// 0...1 local transient/onset density.
    public var transientDensity: Double

    /// 0...1 stability of the local chroma/key evidence.
    public var harmonicStability: Double

    /// Strongest local key estimate when evidence is sufficient.
    public var localKey: KeyEstimatePortable?

    /// 0...1 broad spectral occupancy/density.
    public var spectralDensity: Double
}
```

Names may differ slightly, but all of those concepts must exist.

### Computation

Reuse the STFT / beat-synchronous material already created by `FullAnalysis`.

Do **not** decode and re-run a second complete FFT pipeline for each phrase.

Compute phrase aggregates while the spectral/beat data is still in memory.

### Normalization

All planner-facing descriptor values must be bounded and documented.

Prefer `[0,1]` except existing energy scales if compatibility argues otherwise.

### Phrase type integration

Extend `Phrase` additively if appropriate:

```swift
public var descriptors: PhraseLocalDescriptors?
```

If modifying the existing initializer, supply a default `nil` argument to preserve source compatibility.

## Tests

Use synthetic material designed to produce:

- bass-heavy phrase vs bass-light phrase;
- bright vs dark phrase;
- transient-dense vs sustained phrase;
- stable tonic vs harmonically unstable phrase.

Assert directionality/range, not fake precision.

---

# 9. Required feature D — transition clash metrics

## Goal

Expose explainable pairwise metrics independent of UI.

Implement in `ParsoDJEngine`, because they are specifically used to evaluate overlapping DJ transitions.

## Required type

```swift
public struct TransitionClashMetrics: Codable, Sendable, Equatable {
    /// 0 is clean, 1 is severe.
    public var bassCollision: Double
    public var harmonicTension: Double
    public var spectralDensityOverlap: Double
    public var transientCompetition: Double

    /// Nil when the consumer did not provide vocal/semantic evidence.
    public var vocalOverlap: Double?

    /// Convenience combined conflict, documented weights.
    public var combined: Double
}
```

## Required behavior

### Bass collision

High if:

- both candidate phrases have high local bass energy;
- and the technique implies simultaneous low-frequency overlap.

Bass-swap techniques may discount the expected overlap because one side's low band is intentionally removed.

### Harmonic tension

Use local keys when high-confidence; otherwise fall back to whole-track keys.

Reuse one canonical Camelot/key compatibility implementation. Do not create competing key rules.

### Spectral density

High if both sections are dense and the technique creates a long overlap.

### Transient competition

High when both phrases are onset-heavy at the overlap.

### Vocal overlap

The engine must not pretend it can detect vocals if no provider/model exists.

Represent this as `nil` unless optional evidence is provided.

## Tests

- symmetric base metrics where mathematically appropriate;
- technique-aware bass discount;
- missing descriptor behavior is neutral and documented;
- output always finite and bounded.

---

# 10. Required feature E — public TransitionPlanner

## Goal

This is the highest-value 1.2 API.

Platterhead should be able to pass two analyses and receive a short ranked list of musically useful transition proposals.

## Location

Suggested:

`Sources/ParsoDJEngine/TransitionPlanner.swift`

Do not put `TransitionTechnique` or deck-transition semantics into `ParsoAudioAnalysis`.

## Required public types

```swift
public enum TransitionEnergyDirection: String, Codable, Sendable {
    case steady
    case build
    case coolDown
}

public enum TransitionTechnique: String, Codable, Sendable, CaseIterable {
    case longBlend
    case bassSwap
    case filterBlend
    case echoOut
    case quickCut
}

public struct TransitionPlanningIntent: Codable, Sendable, Equatable {
    public var energyDirection: TransitionEnergyDirection

    /// Maximum absolute speed ratio delta. Example 0.06 == 6%.
    public var maxTempoStretch: Double

    /// Preferred transition lengths in bars.
    public var preferredBars: [Int]

    public var allowKeySync: Bool

    /// Maximum number of returned proposals.
    public var limit: Int

    public static let `default`: TransitionPlanningIntent
}
```

Use defaults approximately:

```text
energyDirection = steady
maxTempoStretch = 0.06
preferredBars = [8, 4, 16]
allowKeySync = true
limit = 5
```

## Proposal

```swift
public struct AudioTransitionProposal: Codable, Sendable, Equatable, Identifiable {
    public var id: String

    /// Outgoing source anchor in source-analysis samples.
    public var outSample: Int64

    /// Incoming source anchor in source-analysis samples.
    public var inSample: Int64

    public var outPhraseIndex: Int
    public var inPhraseIndex: Int

    public var bars: Int
    public var technique: TransitionTechnique

    /// Playback-rate ratio required for B relative to A.
    public var incomingTempoRatio: Double

    public var keySyncRecommended: Bool
    public var keyShiftSemitones: Int?

    public var score: Double
    public var confidence: Double
    public var clashes: TransitionClashMetrics
    public var breakdown: TransitionScoreBreakdown
}
```

## Score explanation

```swift
public struct TransitionScoreBreakdown: Codable, Sendable, Equatable {
    public var tempoFit: Double
    public var keyFit: Double
    public var phraseFit: Double
    public var energyFit: Double
    public var clashFit: Double
    public var semanticFit: Double?
    public var anchorConfidence: Double
    public var finalScore: Double
}
```

## Planner API

```swift
public enum TransitionPlanner {
    public static func proposals(
        from: FullAnalysisResult,
        to: FullAnalysisResult,
        intent: TransitionPlanningIntent = .default,
        semanticSimilarity: Double? = nil,
        vocalEvidence: TransitionVocalEvidence? = nil
    ) -> [AudioTransitionProposal]
}
```

Also add overloads for `PortableAnalysisV1` if doing so is clean.

## Required planner behavior

### Candidate phrase topology

Prefer reasonable outgoing phrase types:

1. `outro`
2. `breakdown`
3. late `chorus`
4. late `drop`

Prefer reasonable incoming phrase types:

1. `intro`
2. `build`
3. `breakdown`
4. early `chorus`

Do not hard-block other combinations if the track has incomplete segmentation.

### Anchor constraints

- anchors must land on detected beat-grid positions;
- prefer downbeats;
- transition length must contain a whole number of bars;
- incoming and outgoing anchors must remain inside valid source ranges;
- no proposal may require seeking beyond the track.

### Tempo fit

- reject candidates exceeding `maxTempoStretch`, except exactly documented half/double-time equivalence if existing tempo-family logic confidently supports it;
- avoid surprising 2x/0.5x playback.

### Key fit

Use current Camelot compatibility.

Recommend Key Sync only when:

- it materially improves compatibility;
- the required shift is within the existing engine's safe pitch range;
- source key confidence is adequate.

### Energy direction

For `steady`, minimize abrupt phrase-energy jumps.

For `build`, prefer B phrases whose energy trajectory rises.

For `coolDown`, prefer a controlled decrease.

### Technique selection

Initial deterministic rules:

**longBlend**
- moderate/low density conflict;
- compatible harmonic content;
- no severe bass collision;
- 8 or 16 bars preferred.

**bassSwap**
- both tracks have useful groove;
- bass overlap would otherwise be high;
- 4 or 8 bars.

**filterBlend**
- moderate spectral overlap;
- works where harmonic compatibility is acceptable but density needs management.

**echoOut**
- useful when A should leave quickly;
- useful when A outro is weak but B has a strong phrase start;
- 4 bars or less generally.

**quickCut**
- last-resort technique for highly incompatible overlap;
- phrase/downbeat aligned;
- should not outrank a good blend.

### Ranking

A reasonable initial weight set:

```text
tempoFit          0.20
keyFit            0.17
phraseFit         0.20
energyFit         0.13
clashFit          0.20
anchorConfidence  0.10
semanticFit       optional modifier / renormalized when present
```

Do not blindly copy these numbers if tests prove pathological ranking. Keep them in one documented configuration type and preserve deterministic order.

### Stable tie break

Tie break in order:

1. final score descending;
2. clash combined ascending;
3. phrase confidence descending;
4. outgoing sample ascending;
5. incoming sample ascending;
6. technique raw value ascending.

## Tests

Create a dedicated `TransitionPlannerTests`.

Cover:

- deterministic proposals;
- downbeat alignment;
- no out-of-bounds anchors;
- max tempo stretch;
- harmonic compatibility;
- Key Sync recommendation;
- bass swap chosen for bass collision;
- long blend chosen for sparse compatible phrases;
- echo/cut fallback behavior;
- energy build intent;
- missing phrase analysis fallback;
- missing key fallback;
- stable ties;
- limit behavior;
- proposal Codable round trip.

---

# 11. Required feature F — sample-clock SmartFader scheduler

## Goal

The current live `DJEngine` depends on the app calling:

```swift
tickAutomation(elapsed:)
```

This is unacceptable as the timing source for Platterhead transition audition because display frames can jitter, suspend, or be throttled.

In 1.2, audio automation timing must be driven by the same sample/frame clock as audio rendering.

## Compatibility

Keep:

```swift
public func tickAutomation(elapsed: TimeInterval)
```

for source compatibility, but SmartFader sound must no longer require it.

`tickAutomation` may remain useful for non-audio UI bookkeeping or deprecated behavior, but a caller that never invokes it must still hear a correctly timed scheduled SmartFader transition.

ScratchBank behavior may continue to use host ticking in 1.2 if changing it would broaden scope; do not couple the SmartFader fix to an unnecessary ScratchBank rewrite.

## Public state

```swift
public enum SmartFaderAutomationState: String, Codable, Sendable {
    case idle
    case armed
    case running
    case tail
    case completed
    case cancelled
}
```

Expose a value snapshot:

```swift
public struct SmartFaderAutomationSnapshot: Sendable, Equatable {
    public var state: SmartFaderAutomationState
    public var startMasterFrame: Int64?
    public var endMasterFrame: Int64?
    public var progress: Double
    public var technique: TransitionTechnique?
}
```

## Scheduling request

```swift
public struct SmartTransitionRequest: Sendable, Equatable {
    public var outgoingDeckIndex: Int
    public var incomingDeckIndex: Int

    public var outgoingAnchorSample: Int64
    public var incomingAnchorSample: Int64

    public var startMasterFrame: Int64
    public var bars: Int
    public var technique: TransitionTechnique

    public var tail: SmartFader.Tail
    public var keySync: Bool
}
```

It is acceptable to use `Deck` references in a convenience API, but the internal scheduled payload sent to the native engine must contain stable indices and scalar values, not Swift object references.

## Required public convenience

Something equivalent to:

```swift
public func arm(
    from: Deck,
    to: Deck,
    proposal: AudioTransitionProposal,
    startAtMasterFrame: Int64? = nil,
    tail: Tail = .none
) throws
```

Also keep the current immediate `performTransition(from:to:over:)` and implement it using the new scheduler.

## Scheduling behavior

When armed:

1. calculate or accept exact master start frame;
2. prepare B at `inSample`;
3. preserve A at `outSample` when the scheduled window begins;
4. establish tempo/sync plan;
5. establish optional key-sync shift;
6. run technique-specific curves from sample position;
7. enter tail state if required;
8. finish in deterministic state with B active;
9. emit or expose completion.

### Important

Do not perform heavyweight `seek`, decoding, allocation, or TrackAnalysis work on the render thread. All required state must be ready before the schedule becomes active.

## Technique automation

### longBlend
- cosine/equal-power crossfade;
- gradual low-frequency management;
- no abrupt EQ steps.

### bassSwap
- incoming low band initially reduced;
- outgoing low band yields near phrase midpoint;
- incoming low band restores after swap;
- crossfade coordinated with swap.

### filterBlend
- complementary filter movement with bounded resonance;
- maintain loudness within reasonable tolerance.

### echoOut
- shorter blend;
- outgoing tail;
- B becomes dominant promptly.

### quickCut
- short but smoothed crossfade;
- no click/discontinuity.

All continuous parameters must retain existing 5–20 ms smoothing expectations.

## Deterministic tests

Use `HeadlessDJEngine`.

Tests must prove:

- automation progresses without `tickAutomation`;
- same number of rendered frames gives same state/progress;
- start frame honored;
- end frame honored;
- cancellation works at deterministic frame;
- each technique completes;
- no NaNs/infinities;
- output continuity around state transitions;
- B is active/dominant at completion;
- existing SmartFader tests remain green.

---

# 12. Required feature G — offline transition preview renderer

## Goal

Platterhead needs to preview candidate A→B transitions without claiming the device audio graph first.

The engine already has `HeadlessDJEngine.render(frames:)`. 1.2 should expose a high-level wrapper instead of forcing each app to reproduce deck loading, scheduling and buffer concatenation.

## Suggested API

```swift
public struct TransitionPreviewConfiguration: Sendable, Equatable {
    public var preRollBars: Int
    public var postRollBars: Int
    public var sampleRate: Double

    public static let `default`: TransitionPreviewConfiguration
}

public struct TransitionPreview: Sendable {
    public var pcm: PCMBuffer
    public var transitionStartFrame: Int64
    public var transitionEndFrame: Int64
}

public enum TransitionPreviewRenderer {
    public static func render(
        from outgoing: TransitionPreviewSource,
        to incoming: TransitionPreviewSource,
        proposal: AudioTransitionProposal,
        configuration: TransitionPreviewConfiguration = .default
    ) throws -> TransitionPreview
}
```

Source should contain decoded PCM plus the analysis required by `Deck.load`.

If a URL convenience is added, decoding must occur before engine rendering and outside a real-time callback.

## Requirements

- device-free;
- deterministic;
- same native DSP as live engine;
- handles proposal anchors;
- handles tempo ratio;
- handles optional Key Sync;
- uses the same SmartFader technique scheduler;
- returns stereo PCM;
- no implicit file write.

Optional conveniences may encode WAV/AAC using existing core encoders.

## Tests

- deterministic hash/summary for generated synthetic sources;
- correct frame count;
- transition starts/ends where declared;
- non-silent A pre-roll;
- non-silent B post-roll;
- no clipping beyond documented limiter behavior;
- same proposal produces substantially equivalent automation state live/headless.

---

# 13. Required feature H — host-safe audio ownership

## Goal

Platterhead's normal player uses its own playback lifecycle. Entering Transition Lab must not force the app into opaque competing audio graphs.

Current `DJEngine.start()` remains supported.

Add a host integration seam.

## Preferred API

Implement an additive overload:

```swift
public func start(
    using hostEngine: AVAudioEngine,
    destination: AVAudioNode? = nil
) throws
```

Behavior:

- attach PAE's source node to the supplied engine;
- connect to `destination ?? hostEngine.mainMixerNode`;
- do **not** call `hostEngine.start()` if it is already running;
- if it is not running, document whether PAE starts it or requires the caller to do so;
- do not deactivate the host's audio session on `stop`;
- cleanly detach PAE-owned nodes on stop.

Also expose enough state to distinguish:

```swift
public enum DJEngineHostMode {
    case ownedEngine
    case externalEngine
}
```

Alternative acceptable design:

```swift
public func makeSourceNode(format: AVAudioFormat) throws -> AVAudioSourceNode
```

plus a documented lifecycle, **if** ownership is unambiguous and configuration-change recovery remains correct.

The final design must make the Platterhead sequence possible:

```text
pause AVPlayer
activate/keep host audio session
start PAE transition engine
practice
stop/detach PAE
resume AVPlayer if desired
```

without two hidden AVAudioEngines fighting for the route.

## Recovery

`recoverGraph()` must behave correctly in both owned and host modes.

If automatic external-host recovery would be surprising, expose a clear callback/event requiring the host to reattach.

## Tests

Where device graph tests cannot run in pure SwiftPM:

- test state/lifecycle logic with mocks where possible;
- keep an iOS simulator build gate;
- add a focused Apple-only integration test if repository conventions support it;
- no regression to existing `start()`.

---

# 14. Required feature I — lightweight transition-lab profile

## Goal

A two-deck phone practice surface should not pay avoidable runtime cost for unused full-booth paths.

## API

```swift
public enum DJEngineProfile: String, Codable, Sendable {
    case full
    case transitionLab
}
```

Extend initializers additively:

```swift
public init(
    sampleRate: Double = 48_000,
    maxFramesPerRender: Int = 512,
    deckCount: Int = 4,
    profile: DJEngineProfile = .full
)
```

For `.transitionLab`:

- clamp/request two decks unless explicitly documented otherwise;
- bypass mic DSP;
- bypass sampler processing;
- bypass booth output work;
- bypass unused pro-routing work when it saves measurable CPU;
- keep:
  - two deck playback;
  - tempo/key lock;
  - sync;
  - hot cues;
  - loops;
  - EQ;
  - filter;
  - crossfader;
  - telemetry;
  - SmartFader;
  - preview renderer;
  - master limiter.

Do not break public accessors for `mic` or `sampler`; they may exist but remain inactive in the native processing profile.

## Acceptance

Benchmark relative render load using the existing telemetry / headless timing harness.

Do not invent a required percentage improvement if none exists. The gate is:

- profile causes no higher CPU/render cost than full for the same two-deck workload;
- profile demonstrates a repeatable improvement when bypassed paths were previously active;
- output for shared enabled paths remains equivalent within test tolerance.

---

# 15. Required feature J — persistable DJ preparation snapshot

## Goal

A prepared transition practice session should survive app suspension/relaunch without requiring the app to reverse-engineer engine-private state.

## Public types

```swift
public struct HotCueSnapshot: Codable, Sendable, Equatable {
    public var slot: Int
    public var sample: Int64
}

public struct LoopSnapshot: Codable, Sendable, Equatable {
    public var startSample: Int64
    public var lengthBeats: Int
    public var isActive: Bool
}

public struct DeckPreparationSnapshot: Codable, Sendable, Equatable {
    public var playheadSample: Int64
    public var tempoPercent: Double
    public var keyLockEnabled: Bool
    public var keyShiftSemitones: Int
    public var hotCues: [HotCueSnapshot]
    public var loop: LoopSnapshot?
}

public struct DJPreparationSnapshot: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var decks: [DeckPreparationSnapshot]
    public var crossfader: Double
}
```

Do **not** put application track IDs/URLs into the generic engine snapshot.

The app owns mapping of deck index to track identity.

## API

```swift
public func preparationSnapshot() -> DJPreparationSnapshot
public func restorePreparationSnapshot(_ snapshot: DJPreparationSnapshot) throws
```

Restoration assumes compatible tracks are already loaded.

If a snapshot references an out-of-range hot-cue slot or deck, throw a documented error rather than trapping.

## Tests

- Codable round trip;
- snapshot/restore symmetry;
- hot cue restore;
- loop restore;
- key lock/shift restore;
- tempo restore;
- invalid schema/deck/slot errors.

---

# 16. Required feature K — semantic transition-ranking adapter

## Goal

Platterhead's differentiator is private local semantic discovery. The transition engine should accept semantic similarity when the app has it, but 1.2 must not bundle a model or duplicate existing semantic infrastructure.

## Current reality

`ParsoAudioNeural` already has:

- `SemanticModel`;
- `CoreMLSemanticModel`;
- `DeterministicFakeSemanticModel`;
- `CLAPEmbedder`;
- `HybridRanker`.

Therefore 1.2 should add only missing ergonomic glue.

## Required addition

Provide a small transition-facing adapter that can produce a normalized similarity for two embeddings and/or text target.

Example:

```swift
public enum SemanticSimilarity {
    public static func cosine(_ a: [Float], _ b: [Float]) -> Double
}
```

If a whole-track embedding helper is already present elsewhere in the target by implementation time, reuse it.

Otherwise add a caller-controlled pipeline such as:

```swift
public actor TrackSemanticEmbedder {
    public init(
        audioModel: any SemanticModel,
        preprocessor: AudioEmbeddingPreprocessor
    )

    public func embedding(for pcm: PCMBuffer) async throws -> [Float]
}
```

Only add this if the current `CLAPEmbedder` cannot already provide equivalent whole-track functionality without app duplication.

### Planner integration

The `TransitionPlanner` accepts a precomputed `semanticSimilarity: Double?`.

Do not make `ParsoDJEngine` depend directly on CoreML or a semantic model.

That preserves modularity:

```text
ParsoAudioNeural -> app computes similarity -> TransitionPlanner
```

## Tests

- cosine similarity exact basics;
- deterministic fake model integration if helper added;
- nil semantic score does not bias ordering;
- present semantic score is incorporated with documented renormalization.

---

# 17. Required feature L — consumer contract test

Create a small set of tests whose purpose is specifically:

> Can Platterhead implement Transition Lab using only public PAE 1.2 APIs?

Suggested suite:

`Tests/ParsoDJEngineTests/PlatterheadContractTests.swift`

It must execute this flow without `@testable` access to internal engine implementation where practical:

```swift
1. Generate/load two synthetic or fixture PCM tracks.
2. Run FullAnalysis.
3. Convert each to PortableAnalysisV1 and round-trip encode/decode.
4. Ask TransitionPlanner for proposals.
5. Assert at least one valid proposal for a known compatible pair.
6. Render a device-free preview from the top proposal.
7. Create HeadlessDJEngine(profile: .transitionLab, deckCount: 2).
8. Load both tracks.
9. Arm the SmartFader from the proposal.
10. Render through completion without calling tickAutomation.
11. Snapshot preparation state.
12. Create/reload compatible engine state and restore snapshot.
13. Assert telemetry/state is sane and finite.
```

Also include a deliberately poor pairing and assert:

- lower proposal score;
- worse clash metrics or fallback technique;
- no crash.

This suite is a core release gate.

---

# 18. Release phases

Implement in this order. Keep every commit buildable and green.

## Phase 0 — baseline + release plan

### Work

- checkout baseline;
- read required docs;
- run fixture download;
- run release test suite;
- create/update `current_status.md`;
- add a committed planning doc:
  - `docs/PLATTERHEAD_1_2_PLAN.md`
  - this handoff may be copied verbatim or summarized there;
- update `docs/SPEC.md` with a new 1.2 transition-intelligence section before implementation diverges.

### Gate

Baseline 1.1.1 tests green before any feature work.

### Suggested commit

```text
docs(spec): define Platterhead transition intelligence for 1.2
```

---

## Phase 1 — portable analysis + staged analysis

### Work

- `PortableAnalysisV1`;
- schema/version constants;
- DTO conversions;
- async staged/cancellable analysis;
- tests.

### Gate

- existing analysis suites green;
- new portable/staged suites green;
- synchronous and async results equivalent.

### Suggested commits

```text
feat(analysis): add versioned portable analysis format
feat(analysis): add cancellable staged full analysis
```

---

## Phase 2 — phrase-local descriptors

### Work

- descriptor type;
- pipeline aggregation;
- portable serialization;
- synthetic tests;
- real-fixture sanity checks.

### Gate

- no duplicate full-track FFT pass per phrase;
- bounded finite descriptor values;
- existing phrase segmentation unchanged except additive fields.

### Suggested commit

```text
feat(analysis): add phrase-local transition descriptors
```

---

## Phase 3 — clash metrics + planner

### Work

- `TransitionClashMetrics`;
- `TransitionPlanningIntent`;
- `TransitionTechnique`;
- `AudioTransitionProposal`;
- score breakdown;
- deterministic planner;
- tests.

### Gate

- Platterhead contract can obtain ranked valid proposals from analysis alone;
- tie order deterministic.

### Suggested commits

```text
feat(engine): add transition clash metrics
feat(engine): add phrase-aware transition planner
```

---

## Phase 4 — sample-clock SmartFader

### Work

- scheduled automation state;
- frame-bound scheduler;
- technique automation;
- completion/cancellation;
- old API compatibility;
- headless tests;
- native C/C++ changes if required.

### Gate

This test must pass:

```swift
let e = makeCompatibleHeadlessPair()
let proposal = TransitionPlanner.proposals(...).first!
e.mixer.smartFader.arm(from: e.deckA, to: e.deckB, proposal: proposal)
for _ in 0..<N {
    _ = e.render(frames: 512)
}
// No tickAutomation() anywhere.
#expect(e.mixer.smartFader.snapshot.state == .completed)
```

### Suggested commits

```text
feat(engine): drive SmartFader from master sample clock
feat(engine): add scheduled transition recipes
```

---

## Phase 5 — offline preview renderer

### Work

- high-level preview source;
- renderer;
- use same headless DSP and SmartFader scheduler;
- synthetic/golden tests.

### Gate

- deterministic;
- device-free;
- no parallel transition DSP implementation.

### Suggested commit

```text
feat(engine): add offline transition preview renderer
```

---

## Phase 6 — host audio integration + transition profile

### Work

- external AVAudioEngine host seam;
- graph lifecycle/recovery;
- profile enum/config;
- bypass unused native paths;
- tests and iOS build.

### Gate

- legacy `DJEngine.start()` still works;
- host path compiles and lifecycle tests pass;
- transition profile does not alter enabled-path DSP behavior.

### Suggested commits

```text
feat(engine): support caller-owned AVAudioEngine host
feat(engine): add lightweight transitionLab profile
```

---

## Phase 7 — preparation snapshot + semantic glue

### Work

- preparation snapshot;
- restoration;
- versioned validation;
- semantic similarity helper only as necessary;
- planner semantic integration tests.

### Gate

- no bundled model;
- no duplicate semantic protocol;
- snapshot is independent of app track IDs.

### Suggested commits

```text
feat(engine): add codable DJ preparation snapshots
feat(neural): expose transition semantic similarity helpers
```

---

## Phase 8 — Platterhead contract + real audio acceptance

### Work

- public API contract test;
- fixture transition matrix;
- generate preview artifacts for human review;
- performance checks;
- route/configuration smoke on Apple simulator/device where available.

### Real-audio acceptance matrix

Use existing Creative Commons fixtures. Choose at minimum:

1. compatible tempo + compatible key;
2. compatible tempo + incompatible key;
3. BPM stretch near allowed limit;
4. bass-heavy pair;
5. sparse/ambient pair;
6. high-transient pair.

For each pair record:

- chosen A phrase/type;
- chosen B phrase/type;
- bar length;
- technique;
- tempo ratio;
- key recommendation;
- score breakdown;
- clash metrics;
- preview artifact path.

### Human listening gate

The maintainer should listen to the generated preview pack and record:

- no obvious click/discontinuity;
- phrase alignment sounds intentional;
- bass swap actually reduces mud;
- long blend stays coherent where selected;
- echo out leaves cleanly;
- no obvious progressive beat drift through the transition.

Do not fabricate this approval.

If no listener is available, leave a clear release blocker rather than claiming approval.

### Suggested commit

```text
test(engine): add Platterhead 1.2 consumer acceptance
```

---

## Phase 9 — versioning, docs, release

Perform only after every earlier gate is green.

See §19–§21.

---

# 19. Version-bump checklist

The baseline currently contains hard-coded `1.1.1` release references in multiple packaging and CI locations.

Before tagging, search the first-party repository for:

```bash
git grep -n '1\.1\.1'
```

Update **release/version references** to `1.2.0`.

Do **not** alter third-party source comments that happen to contain a dependency's own `1.1.1` version, such as vendored libogg historical test comments.

At minimum inspect/update these first-party locations:

- `CMakeLists.txt`
  - `project(... VERSION 1.2.0 ...)`
- `bindings/python/pyproject.toml`
  - Python package version;
- `bindings/javascript/package.json`
  - JS package version;
- JavaScript lockfile if version metadata is present;
- `Bindings/ParsoAudioAndroid/build.gradle.kts`
  - Maven publication version;
- `Bindings/ParsoAudioAndroidConsumer/build.gradle.kts`
  - `versionName`;
  - local dependency version if specified;
- `Bindings/ParsoAudioAndroidConsumer/README.md`
  - consumer example version;
- `.github/workflows/ci.yml`
  - expected local Maven artifact paths currently containing `1.1.1`;
- `scripts/setup-linux.sh`
  - expected package paths/version strings;
- `scripts/download-fixtures.sh`
  - project User-Agent;
- `scripts/download-samples.sh`
  - project User-Agent;
- `README.md`
  - current release wording;
- `docs/SPEC.md`
  - current stable version wording;
- `CHANGELOG.md`
  - current release wording and new `1.2.0` entry.

Also run targeted searches:

```bash
git grep -n 'version = "1\.1\.1"'
git grep -n 'VERSION 1\.1\.1'
git grep -n 'versionName = "1\.1\.1"'
git grep -n 'parso-audio-engine/1\.1\.1'
git grep -n 'parso-audio-android:1\.1\.1'
git grep -n '/1\.1\.1/'
```

The release commit must leave no stale first-party 1.1.1 package-version expectation that should now identify the current release.

---

# 20. Documentation requirements

## 20.1 CHANGELOG

Add:

```markdown
## [1.2.0] - 2026-09-XX

### Added
- versioned portable analysis persistence;
- staged/cancellable FullAnalysis;
- phrase-local transition descriptors;
- phrase-aware TransitionPlanner;
- explainable clash metrics and score breakdowns;
- sample-clock SmartFader scheduling;
- explicit transition techniques and phrase anchors;
- offline transition preview rendering;
- host-owned AVAudioEngine integration;
- transitionLab engine profile;
- codable preparation snapshots;
- Platterhead public consumer contract tests.

### Changed
- SmartFader automation no longer depends on display-link timing;
- immediate SmartFader API delegates to frame-clock scheduling;
- analysis records algorithm/schema identifiers.

### Compatibility
- existing 1.1.1 DJ APIs remain available;
- no model weights are bundled;
- C/native ABI remains compatible unless specifically documented.
```

Use exact final names.

## 20.2 README

Add a concise **Transition Intelligence / Platterhead** section showing:

```swift
let a = try FullAnalysis.run(url: urlA)
let b = try FullAnalysis.run(url: urlB)

let proposals = TransitionPlanner.proposals(from: a, to: b)
let best = proposals[0]

let preview = try TransitionPreviewRenderer.render(
    from: sourceA,
    to: sourceB,
    proposal: best
)
```

And a live example:

```swift
let engine = DJEngine(deckCount: 2, profile: .transitionLab)
try engine.start()
...
try engine.mixer.smartFader.arm(
    from: engine.deckA,
    to: engine.deckB,
    proposal: best
)
```

Explicitly say:

- automation is engine-clock driven;
- no display-link tick is required for sound;
- caller-supplied semantic models/weights remain optional.

## 20.3 SPEC

Document normative behavior for:

- analysis schema;
- staged analysis;
- local descriptors;
- planner scoring;
- clash metrics;
- SmartFader scheduler state machine;
- host graph ownership;
- session snapshot schema;
- deterministic tie breaks.

Tests should cite these new spec sections in comments where the repo convention uses spec IDs.

---

# 21. Verification and release gate

Before the release commit:

## Swift / macOS

```bash
./scripts/download-fixtures.sh
swift build -c release -v -Xswiftc -warnings-as-errors
swift test -c release -v -Xswiftc -warnings-as-errors
```

## Repository scripts

```bash
bash -n scripts/setup-linux.sh
bash -n scripts/generate-linux-tts-review.sh
git diff --check
```

## Native CMake

```bash
cmake -S . -B build-native \
  -DPARSO_BUILD_TESTS=ON \
  -DCMAKE_BUILD_TYPE=Release
cmake --build build-native --parallel
ctest --test-dir build-native --output-on-failure
```

## SPDX / license guard

Run the existing CI guard unchanged.

No GPL/LGPL/AGPL text or dependency may enter the tree.

## Apple builds

Build the package for:

- iOS simulator;
- watchOS simulator;
- macOS.

New transition APIs may be watchOS-unavailable when they rely on AVAudioEngine/Neural platform restrictions, but the overall package must still compile for existing supported watch products.

Use compile guards narrowly.

## Android / portable bindings

The 1.2 transition planner itself does **not** have to be exposed through every non-Swift binding for this release, because Platterhead is the release driver.

However, all existing bindings must still:

- compile;
- package;
- consume the `1.2.0` version;
- pass existing tests;
- preserve native ABI.

Do not break Android/Python/JS/C# merely because the new feature is Swift-first.

## CI

Push the final release branch and require every applicable `.github/workflows/ci.yml` job to pass.

Do not tag first and hope CI turns green later.

---

# 22. Performance acceptance

1.2 adds analysis/planning work but must not damage real-time playback.

## Planner

For already-analyzed tracks:

- transition proposal generation should be effectively interactive;
- do not perform audio decode or STFT inside `TransitionPlanner`;
- planner operates on analysis values only.

Target behavior: proposal generation for two normal tracks should complete comfortably within a UI interaction budget on a modern iPhone-class CPU. Do not hard-code a fake benchmark threshold into tests if CI machines vary wildly; record measurements in release notes or acceptance artifacts.

## Analysis

Staged analysis may use the same CPU work as current analysis but must:

- not run on main actor;
- support cancellation;
- avoid unnecessary duplicate transforms.

## Preview renderer

Offline rendering may run faster or slower than realtime, but:

- must not allocate per sample;
- must use bounded chunks;
- must not require audio hardware.

## Live engine

Existing underrun/starved-frame behavior must not regress.

Test the transition profile with:

- two playing decks;
- key lock;
- sync;
- EQ;
- filter;
- SmartFader.

Record `renderLoad` and `starvedFrames`.

---

# 23. Error behavior

Public new APIs must fail through typed errors, not traps, for caller mistakes.

Examples:

```swift
public enum TransitionPlanningError: Error {
    case insufficientAnalysis
    case incompatibleSampleDomain
}

public enum TransitionSchedulingError: Error {
    case invalidDeck
    case trackNotLoaded
    case invalidAnchor
    case invalidBarCount
    case tempoStretchExceeded
    case scheduleInPast
}

public enum PreparationSnapshotError: Error {
    case unsupportedSchema(Int)
    case incompatibleDeckCount
    case invalidCueSlot(Int)
}
```

`TransitionPlanner.proposals` may reasonably return `[]` instead of throwing when there is simply no valid transition under an intent.

Do not trap on:

- empty phrase arrays;
- nil beat grid;
- missing key;
- empty waveform;
- unsupported snapshot schema;
- invalid proposal anchors from caller-created payloads.

---

# 24. Backwards compatibility checklist

Before release, verify source compatibility by compiling representative existing call patterns:

```swift
let e = DJEngine()
try e.start()
e.deckA.play()
e.mixer.smartFader.isEnabled = true
e.mixer.smartFader.tail = .echo
e.mixer.smartFader.performTransition(from: e.deckA, to: e.deckB, over: 2)
e.tickAutomation(elapsed: 1.0 / 60.0)
```

That code should still compile.

Its audio automation may now internally use sample-clock scheduling.

Also preserve:

- `HeadlessDJEngine()` default behavior;
- 4-deck default;
- current `Deck.load(_ analysis: TrackAnalysis, buffer: PCMBuffer)`;
- current `FullAnalysis.run`;
- current `TrackAnalyzer`;
- current `ScratchBank`;
- current recording APIs;
- current BeatFX/ColorFX APIs;
- current `SemanticModel` APIs.

No user should need to migrate to Platterhead-specific APIs unless they want the new functionality.

---

# 25. Release artifact procedure

Follow the repository's established 1.1.1 release style.

At minimum:

1. Verify clean working tree.
2. Ensure `CHANGELOG.md` has final date and content.
3. Ensure version strings are `1.2.0`.
4. Run all release gates.
5. Commit release metadata:

```text
docs(release): finalize 1.2.0 Platterhead transition release
```

6. Tag:

```bash
git tag -a 1.2.0 -m "1.2.0 — Platterhead transition intelligence"
git push origin 1.2.0
```

7. Produce source artifact from the exact tag, for example:

```bash
git archive \
  --format=tar.gz \
  --prefix=parso-audio-engine-1.2.0/ \
  -o parso-audio-engine-1.2.0.tar.gz \
  1.2.0

shasum -a 256 parso-audio-engine-1.2.0.tar.gz \
  > parso-audio-engine-1.2.0.tar.gz.sha256
```

8. Create GitHub release `1.2.0`.
9. Attach:
   - `parso-audio-engine-1.2.0.tar.gz`
   - `parso-audio-engine-1.2.0.tar.gz.sha256`
10. Use release notes derived from §26.
11. Verify the tag resolves to the intended release commit.
12. Verify the uploaded checksum matches local artifact.
13. Verify SwiftPM can resolve exact tag `1.2.0` from a clean temporary consumer.
14. Verify the Android local Maven package identifies `1.2.0`.
15. Verify Python/JS package metadata identify `1.2.0`.

If the repository has an established release helper that produces equivalent artifacts, use it rather than adding a duplicate script.

---

# 26. Suggested GitHub release notes

Use final API names, but the release should communicate this structure:

## 1.2.0 — Platterhead transition intelligence

### Highlights

- Phrase-aware, deterministic transition planning between analyzed tracks.
- Explainable recommendations with BPM, Camelot/key, energy, phrase topology and local clash metrics.
- Engine-clock SmartFader scheduling with explicit phrase anchors and transition techniques.
- Device-free offline transition preview rendering through the same DSP path used live.
- Versioned portable analysis records for reliable local caching.
- Staged, cancellable full-track analysis for responsive on-device workflows.
- Caller-owned AVAudioEngine hosting and a lightweight two-deck Transition Lab profile.
- Codable DJ preparation snapshots for persistent set practice.
- Optional semantic similarity integration using the existing caller-supplied neural-model seam; no model weights ship with the engine.

### Platterhead workflow enabled

```text
analyze → rank transitions → preview → practice → persist
```

### Compatibility

- Existing 1.1.1 DJ APIs remain available.
- Existing 4-deck / pro mixer / turntablism capabilities are unchanged.
- No account, cloud service or bundled neural checkpoint is introduced.
- Existing portable/native package gates remain supported.

### Acceptance

State the actual test counts and human-listening result only after they are known.

Never copy old 1.1.1 test counts into 1.2 release notes.

---

# 27. Platterhead handoff after 1.2.0 ships

The final release response / status note should give the downstream app agent this exact migration guidance:

```text
Pin parso-audio-engine exactVersion 1.2.0.

Use:
- ParsoAudioAnalysis:
  - FullAnalysis.analyze(...)
  - PortableAnalysisV1
  - phrase-local descriptors
- ParsoDJEngine:
  - TransitionPlanner
  - AudioTransitionProposal
  - TransitionPreviewRenderer
  - DJEngine(profile: .transitionLab, deckCount: 2)
  - scheduled/sample-clock SmartFader
  - DJPreparationSnapshot
- ParsoAudioNeural:
  - existing SemanticModel / CLAPEmbedder as optional private model seam

Delete or do not implement app-local duplicates of:
- TransitionPlanner scoring;
- clash calculations;
- analysis serialization;
- display-link-driven SmartFader timing;
- offline transition rendering.
```

The Platterhead app still owns:

- track/library identity;
- SQLite persistence;
- asset downloading;
- semantic index/storage;
- UI;
- playlist/set structure;
- keep/reject/hard feedback;
- audio-player-to-Transition-Lab lifecycle coordination.

The engine owns:

- analysis;
- transition reasoning primitives;
- transition execution;
- preview audio;
- deck prep state.

---

# 28. Release-blocking tests checklist

The agent must be able to mark every item below complete before tagging.

## Analysis

- [ ] `PortableAnalysisV1` Codable round trip
- [ ] schema rejection
- [ ] sync/async FullAnalysis equivalence
- [ ] staged event order
- [ ] cancellation
- [ ] phrase-local descriptor range/directionality
- [ ] real fixture analysis unchanged/plausible

## Planner

- [ ] deterministic ordering
- [ ] downbeat alignment
- [ ] valid source bounds
- [ ] tempo limit
- [ ] key compatibility
- [ ] key-sync recommendation
- [ ] energy-direction behavior
- [ ] technique selection
- [ ] clash metrics bounded
- [ ] missing-analysis graceful behavior
- [ ] proposal Codable round trip

## SmartFader

- [ ] no display-link requirement
- [ ] exact master start frame
- [ ] deterministic completion frame
- [ ] cancellation
- [ ] long blend
- [ ] bass swap
- [ ] filter blend
- [ ] echo out
- [ ] quick cut
- [ ] smoothed output / no click regression
- [ ] old immediate API remains functional

## Preview

- [ ] device-free
- [ ] deterministic
- [ ] A pre-roll audible
- [ ] B post-roll audible
- [ ] proposal anchor honored
- [ ] preview uses same scheduler/DSP

## Host integration

- [ ] owned engine start/stop unchanged
- [ ] host engine attach
- [ ] host engine detach
- [ ] recovery behavior documented/tested
- [ ] no unintended host shutdown

## Profile/snapshot

- [ ] transitionLab profile
- [ ] render load sanity
- [ ] preparation snapshot round trip
- [ ] restore cue/loop/tempo/key state
- [ ] invalid snapshot errors

## Semantic

- [ ] no new bundled weights
- [ ] existing `SemanticModel` retained
- [ ] optional similarity integration
- [ ] nil semantic input neutral

## Consumer

- [ ] `PlatterheadContractTests` green
- [ ] real audio preview pack generated
- [ ] human listening approval recorded truthfully

## Repo/release

- [ ] Swift release tests green
- [ ] native CMake/CTest green
- [ ] iOS build green
- [ ] watchOS build green
- [ ] Android existing gates green
- [ ] Python existing gates green
- [ ] JS existing gates green
- [ ] C# existing gates green
- [ ] SPDX guard green
- [ ] no whitespace/script validation failures
- [ ] first-party version strings updated to 1.2.0
- [ ] README updated
- [ ] SPEC updated
- [ ] CHANGELOG updated
- [ ] exact SwiftPM 1.2.0 consumer smoke passes
- [ ] tag created from green release commit
- [ ] source tarball checksum verified
- [ ] GitHub release published

---

# 29. Suggested `current_status.md` initialization for this release

Use the repo's untracked ledger policy.

Suggested starting state:

```markdown
# current_status.md  (untracked — do not commit)

Phase: 1.2 release — Phase 0 of 9
Slice: baseline verification + Platterhead transition spec
Updated: 2026-09-16TXX:XXZ
Last commit: f2bd19e docs(release): finalize 1.1.1 release notes

## Test state
- 1.1.1 baseline release test: pending
- New 1.2 suites: not yet created
- Failing: unknown until baseline run

## Fixtures
- Downloaded: pending
- Real transition preview pack: not generated

## Release gates
- Human transition listening: pending
- Version bump: not started
- CI: not started

## Blockers / Spec questions
- none

## Next action
- Run 1.1.1 baseline release suite and commit docs/SPEC additions for 1.2.
```

Update it after **every commit** per `AGENTS.md`.

---

# 30. Final implementation principle

Do not solve the Platterhead problem by making the application smarter than the engine.

The intended boundary after 1.2 is:

```text
APP
  knows:
    “these are my tracks”
    “this is my playlist”
    “the user wants darker / steadier / higher-energy”
    “the user kept this transition”

ENGINE
  knows:
    “this is what the audio contains”
    “these phrases align here”
    “these sections will or will not overlap cleanly”
    “this transition technique fits these two sections”
    “this is how to execute the transition sample-accurately”
```

When `1.2.0` is tagged, Platterhead should no longer need app-local DSP heuristics to answer:

> “Where should I mix these two tracks, why, and what will it sound like?”

That is the release criterion.
