# Clinamen

Clinamen trains and evaluates reinforcement learning (PPO) policies for **Touhou Project** 2D vertical bullet-hell (danmaku / shmup) video games in the companion `stg-engine` 2D game simulator. Experiments study how policy inputs, attention/recurrent architectures, motor gates, and training objectives affect stage/spellcard completion, survival time, control smoothness, and compute cost. The scenario library covers transcriptions from five Touhou Project titles (TH06, TH14, TH15, TH16, and TH18) plus synthetic practice cards. The repository includes training configurations, evaluation tools, and ONNX export for game autoplay plugins (`TH06NC`, `TH16`, `TH18`).

The current standard-fire Hard study uses an 18-action MQ4-GRU policy at 10 Hz while simulation and collisions run at 60 Hz. The target-valid CNN with a 20-step rollout completed 6,000 updates and passed 7,436 of 8,816 full-pool episodes. Research tracks high-frequency reversals and target guidance alongside completion. [Current research plan](docs/next-steps.md) · [Control evolution and 16-checkpoint comparison](docs/experiments/control-evolution.md) · [Full-pool results by rank](docs/experiments/mq4-hold6.md#409620-续训至-u6000) · [10 Hz training throughput](docs/perf-baseline.md)

| Topic | Documentation |
| --- | --- |
| Results and performance | [Experiment results](docs/experiments.md), [performance baselines](docs/perf-baseline.md), [individual reports](docs/practice-cards/README.md) |
| Attention and activation inspection | [MQ4 attention probe](docs/mq-attention-probe.md) |
| Training and reproduction | [Configurations](configs/README.md), [scripts](scripts/README.md), [training workflow](docs/agent-memory/training-workflow.md), [Magnus compatibility](docs/magnus-migration.md) |
| Scenario library and sources | The verified and full pools share one [scenario catalog](cards/README.md). Set `env.shooting_enabled = false` for dodge-only play. [Transcription workflow](transcribe/README.md), and source-specific guides. TH14 and TH15 authoring has ended. Deferred and excluded scenarios retain their existing status. |
| Checkpoints and archived runs | [Artifact index](docs/training-archive.md) |

## Training implementation

`src/stgtrain/envwrap.py` decodes stg_rl buffers into observations and applies the motor layer. The `featurize/` and `models/` directories implement input representations and networks. `ppo.py` handles optimization, and `train.py` coordinates rollout collection, evaluation, checkpoints, and the curriculum. The registry and configuration select components by version.

The companion stg-engine repository implements projectile simulation, collisions, entity pools, and ECL compilation. stg-agent-proto defines game snapshots and shared C inference code, while renkolab contains native behavior research and game adapters. The model takes a fixed-shape mapping and returns action logits and a value estimate. The tap-enabled policy has 34 actions, including 16 directional taps. The hold-only and single-frame policies have 18. See [repository instructions](AGENTS.md) for cross-repository changes and engine validation.

Dependencies are defined in `pyproject.toml`, `uv.lock`, and `magnus/wheels/`. The current `stg_rl 0.4.15` wheel uses `ENGINE_VER39` and supports per-slot evaluation starts (`reset_eval_slots`), masked stepping (`step_masked`), and compact interior-tick summaries (`step_masked_summary`) in a single native vector environment. Training can override enemy invulnerability per run or use the default for each card. The classic training character supports an optional [parallel shot profile](configs/shots/parallel.json) with single-hit projectiles. The built-in shot table remains the default. The xform pool has 2,048 segments. [Wheel provenance and compatibility](docs/magnus-migration.md#项目自有-wheel)

## Run training on Linux

```bash
git clone https://github.com/Renko6626/Clinamen
cd Clinamen
bash run.sh configs/base.toml my-run       # Install, train, evaluate, plot, and archive
bash run.sh --resume runs/RUN_DIRECTORY   # Resume a run
bash run.sh configs/base.toml --bench     # Benchmark environment and thread counts
```

`base.toml` is the standard TH06 example. Configurations for pretraining on the expanded scenario library are listed separately. Simulation runs on the CPU. In a previous RTX 5090 short run, PPO updates took about 61% of total time and environment steps about 11%. On a new machine, record the CPU model, cgroup quota, and measured throughput. [Configuration index](configs/README.md)

## Environment and throughput probe

The probe checks connectivity to uv, PyPI, and GitHub and records CPU and GPU load. The default run budget is 20 minutes, excluding setup time.

```bash
bash run.sh --probe                         # Optionally add --minutes 60
# Archive: runs/probe-<hostname>-<timestamp>.tar.gz
```

The probe checks connectivity and the Torch download rate, times dependency setup, gathers system information, runs `gpucheck` when CUDA is available, benchmarks environment and thread counts, and runs a time-limited training workload on seven scenarios in `probe/cards`. It records failed stages and archives the available results. `SUMMARY.md` lists the outcomes, `train/plots/load.png` shows system load, and `train/perf.jsonl` contains per-second samples.

## Export an ONNX policy

The exporter combines preprocessing and the policy network into one fixed-shape ONNX graph for the TH06NC and TH18 DLLs. ONNX Runtime runs the graph on the CPU. Older policies use a density map. The MQ-Global model reads individual projectiles and combines global and near-field attention. The original design is in renkolab at `docs/superpowers/specs/2026-09-18-th06nc-onnx-policy-design.md`.

```bash
uv run --frozen python -m stgtrain.export_onnx runs/RUN_DIRECTORY/checkpoints/best.pt --out dist --name j-best
# Outputs: dist/j-best.onnx (about 1.4 MB, inline weights) and dist/j-best.manifest.json
```

The exporter compares logits and the greedy action with PyTorch. It requires a matching action and finite logits, with a maximum absolute difference of `1e-4` for graph 8 and `1e-5` for older graphs. `danger_topk_v2` and `danger_topk_v3` share graph version 2 and its six-column `enemies` input. The last two columns hold enemy velocities, which v2 does not read. Since stg_rl 0.2.0, training reads the engine's Tier 0 `vx` and `vy` for actual frame displacement, excluding teleports. The C adapter's `sa_model_fill` still estimates velocity by entity ID between frames and applies a 16 px teleport guard. Its velocity values may differ from training values. Graphs through version 8 are stateless. Graph 9 (`intent4`, 4 frames) and graph 10 (`intent6`, 6 frames) take a 128-value GRU state and return `next_hidden` alongside 34 action logits. Graph 11 (`hold6`, 6 frames) keeps the same 13 inputs (1,024 projectiles + `hidden[128]`) and returns 18 action logits with the classic direction/Shift motor gate.

To export another featurizer, add its export implementation to `EXPORT_FEATURIZERS`. Update `GRAPH_VERSION` on both sides when changing the graph signature. Distribute artifacts from `dist/` through releases, following the `rl-vX` wheel precedent.

The T6–T8 experiments validated `danger_topk_v8` with 14-dimensional laser tokens that encode local segment geometry, bounded rotational displacement, remaining extension, and warning state. `set_attn_v3` projects projectiles and lasers separately, applies one shared self-attention layer, and pools by hazard type. It replaces the projectile-only attention layer and uses the T5 backbone and PPO settings. [Experiment summary](docs/practice-cards/2026-10-02-laser-stage-summary.md) · [Design and field contract](docs/superpowers/specs/2026-10-01-laser-token-joint-attention-design.md)

The 640-row v8 export uses graph version 6, which appends `laser_start_len: float32[L]` after the version 5 laser array and mask. Each entry must match its laser row and contain the engine's configured full laser length. The B/Shift K8 deployment uses graph version 7, which defaults to 2,048 rows and retains the 12 input names and column order. Export 640 rows explicitly with `--bullets-rows 640`. The current C loader supports graph versions 2–6 as well. [Historical T8 package](docs/practice-cards/2026-10-02-laser-stage-summary.md#工程交付)

The u5500 graph matched the training checkpoint on all 426 greedy actions from 420 simulator frames and six synthetic cases, including empty masks, 1,024 projectiles and 64 lasers. [ORT 1.22 comparison](dist/mq-global-u5500.verification-ort-1.22.0.json)

## TH06NC package

[TH06NC x64 playable package · target-valid u6000](dist/th06nc-ai-hold6-targetvalid-ln-u6000.zip) pairs the graph 12 CNN-GRU with the updated plugin. AUTO runs without a target, and a held left mouse button supplies an explicit target even at the player’s current position. The exported model matched the checkpoint’s greedy action on all 360 tested decisions across three simulated TH06 scenarios using ONNX Runtime 1.22.0. Windows in-game validation is pending.

- **10 Hz no-tap target-guided test package (graph 11, `hold6-mixed` u4000)**: [Download TH06NC x64 hold6-mixed u4000](dist/th06nc-ai-hold6-mixed-u4000.zip) · [Model manifest](dist/hold6-mixed-u4000.manifest.json) · [Release report](dist/th06nc-ai-hold6-mixed-u4000.release.json). Runs MQ4-GRU every six logical frames (18 actions, classic direction/Shift motor gates, 8-frame laser smoothing preserved) with Route B1 target guidance (`AUTO` free dodge, `BYPASS` Boss-first enemy follow with automatic pressure switch to free, and live left-mouse-button guidance). Host C/ORT regressions (graphs 7–11), 60-decision real TH06 card GRU rollout parity (`max_logit_diff = 5.72e-6`, `0/60` mismatches), and x64 DLL cross-build passed; **in-game Windows validation is pending**.
- **15 Hz `intent4` u6000 package (graph 9)**: [Download the TH06NC x64 15 Hz u6000 package](dist/th06nc-ai-intent4-u6000.zip). The MQ4-GRU policy reads the game once every four logical frames and carries its hidden state between decisions. The plugin applies the direction and Shift motor gates every frame and retains eight-frame laser motion smoothing. [Model manifest](dist/intent4-u6000.manifest.json) · [Training and evaluation](docs/experiments/mq4-gru.md#新运动闸-u6000). In ONNX Runtime 1.22.0, the packaged graph matched the checkpoint’s greedy action on all 540 consecutive decisions across three TH06 simulator scenarios. In-game Windows validation is pending.

Close the game, back up matching files and extract all six files next to `th06nc.exe`. Launch normally and press C to cycle `MANUAL → AUTO → BYPASS`. The HUD shows `ONNX` when the model is active. The plugin requires the system VC++ x64 runtime. [Previous MQ-Global u5500 package](dist/th06nc-ai-mq-global-u5500.zip) · [Previous B/Shift K8 build](docs/practice-cards/2026-10-28-th06nc-clean-package.md)

## TH18 portable package

[Download the TH18 v1.00a portable build](dist/th18-ai-mq-global-u5500.zip). It uses the MQ-Global u5500 policy and the existing x86 thcrap adapter. Its graph 8 interface takes 1,024 raw projectile rows. When the game snapshot exceeds that capacity, the shared C adapter selects by distance from the player, preserves snapshot order and masks noncollidable rows. The TH18 extractor supplies supported circular projectiles that its collision-state filter accepts. The graph builds the 56-projectile and 8-laser near field alongside the global input. [Model manifest](dist/mq-global-u5500.manifest.json) · [Previous graph 7 build](docs/practice-cards/2026-10-22-th18-hazard-fix.md)

The archive includes thcrap x86, the AI plugin, the model, and required non-system runtimes. Supply your own game files. Extract the full archive to a short, writable path such as `D:\TH18-AI`, run `TH18-AI.exe`, and select the original TH18 v1.00a executable on first launch.

The default mode is MANUAL. Use F10 to cycle through MANUAL, AUTO, and BYPASS. C, D, and X remain manual and automatic bomb use is disabled. Windows 10 22H2 and Windows 11 are recommended. In-game validation on Windows is pending. [Packaging tool documentation](tools/th18-portable/README.md)

## Scenario library

Completed scenarios are stored in `cards/<th06|th16|th18|synthetic>/`. Transcription materials are under the corresponding source directory in `transcribe/`. The TH14, TH15, TH16 and TH18 damage-enabled drafts are held in local work packages for independent review. Scenario metadata records sources and enabled status, and training configurations select sources and tags explicitly. [Scenario catalog](cards/README.md) · [Damage-enabled migration status](transcribe/README.md#可击破迁移) · [Transcription workflow](transcribe/README.md)

## Development

```bash
uv sync --frozen
uv run --frozen pytest -q
bash run.sh configs/smoke.toml smoke                      # CPU smoke test
uv run --frozen python -m stgtrain.plots runs/RUN_DIRECTORY  # Regenerate plots
```
