# Changelog

## 3.2

- audiocpp engines: transcribe through any OpenAI-compatible audio.cpp
  server instead of in-process engines (`chunks2text.py` gained
  `--audiocpp-api-url` / `--audiocpp-models`; config `stt.audiocpp.api_url` /
  `stt.audiocpp.models`). Engine names are `audiocpp-<model>`. Makes the
  pipeline runnable on machines without an NVIDIA GPU.
- Unified engine dispatch in `chunks2text.py`: one table (`engine_keys`)
  drives engine totals, per-engine resume checks and the transcription loop;
  whisper/mistral blocks are no longer duplicated. Mistral errors now record
  the unified `error` key + chunk `status: error` (the ad-hoc `mistral_error`
  key is gone; existing success records are untouched).
- `text2chapters.py`: an unconfirmed begin chapter (the mandatory opener
  phrase never matched) is skipped instead of crashing with `KeyError(None)`;
  `begin`/`current` are initialized in `__init__`.
- `scripts/test-e2e.sh`: end-to-end smoke test — full pipeline (split → STT
  via the real audio.cpp + mistral endpoints → chapters) on a 30 s sample
  (`e2e_sample.wav`, gitignored) in a temp dir; see README "E2E test".

## 3.1

- Configuration file: `chapter-marker` loads `chapter-marker.toml` (or
  `.json`) from the working directory (or `--config PATH`) with defaults
  matching the previous hardcoded behavior. Covers `pad_url`,
  `nextcloud_remote`, `workdir`, `stt.engines` feature flags, `stt.whisper_model`,
  `stt.mistral` (`api_url`, `model`, `apikey_env`). See
  `chapter-marker.toml.example`. `chunks2text.py` gained `--engines`,
  `--whisper-model`, `--mistral-api-url`; `split-voice.py` gained `--chunkdir`.
- scripts/ layout: `chapter-marker` CLI orchestrates download -> split -> stt ->
  chapters -> upload (docopt), replacing the `doit*.sh` driver scripts.
- CLI wrapper in the nix flake: PATH + PYTHONPATH + CWD `.env` sourcing
  (MISTRAL_APIKEY), so `nix run .#` works from the repo root.
- devShell (direnv) includes the `chapter-marker` package on PATH.
- flake rewritten: poetry2nix dropped (broken: 2024-05 nixpkgs lock, missing
  README for the wheel build, poetry2nix/nixpkgs incompatibility). Minimal
  python313 env instead — speechrecognition 3.18 pulls the standard-aifc /
  audioop-lts shims on >=3.13, no py312 CUDA stack needed. buildEnv lists the
  full runtime closure explicitly; rclone/ffmpeg/curl included for the CLI
  phases.
- `chunks2text.py`: device fallback (`cuda` if available else `cpu`) so the
  CPU-only torch build works.
- parakeet/cohere direct-run engines reverted in favor of a separate STT
  server direction (models, transformers/kernels/maturin override chain and
  the CUDA 12.6 torch stack removed).
- CLI fixes: 1-part non-file input gives a friendly error instead of
  IndexError; `os.replace` for the download rename; `--override` pair guard.
- README rewritten for the flake CLI.

## 3.0

- Third iteration of chapter-marker: silero VAD splitting, whisper + mistral
  STT engines with per-engine resume, state-machine chapter heuristic,
  podlove simple-chapters output. (`doit.sh` driver, poetry2nix flake.)