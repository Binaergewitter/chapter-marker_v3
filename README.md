# chapter-marker v3

Turn a Binärgewitter podcast recording into [podlove simple-chapters](https://github.com/podlove/podlove-specifications/blob/master/podlove-simple-chapters.md) marks.

Pipeline (all phases resumable — re-running picks up where the last run stopped):

1. **download** — fetch the recording from nextcloud via rclone
2. **split** — split at silences into `<SHOW>_chunks/` (silero VAD)
3. **stt** — transcribe chunks with the configured engines into `<SHOW>.json`
4. **chapters** — map transcript to chapter marks (`<SHOW>.chapters.txt`)
5. **upload** — copy the chapters file back to nextcloud

## Usage

Everything runs from the nix flake; no pip, no venv:

```sh
nix run .# -- BGT392_local.flac          # local file, derive show from name
nix run .# -- next:Binärgewitter/BGT392/local.flac   # nextcloud path
nix run .# --                            # current week's show from the BGT pad
nix run .# -- --help                     # all options
nix develop                              # interactive shell with the env
```

The CLI wrapper sources `./.env` from the CWD if present (put `MISTRAL_APIKEY`
there; mistral transcription is skipped without it). Run from the repo root.

Options:

| flag | meaning |
|---|---|
| `-s, --show SHOW` | show number (e.g. BGT392); overrides the input path |
| `-n, --no-download` | skip the rclone download; assume the file exists locally |
| `-f, --force` | re-run all phases even when results already exist |
| `-u, --upload` | upload the chapters file back to nextcloud |
| `-o, --offset MS` | offset (ms) added to all chapter begin marks |
| `--override CHAPTER CHUNKID` | force a chapter onto a chunk number; repeatable |
| `--config PATH` | config file to load (default: `chapter-marker.toml`/`.json` in the working directory) |
| `-v, --verbose` | debug logging |

## Configuration

`chapter-marker` loads `chapter-marker.toml` (or `chapter-marker.json`) from
the working directory automatically; `--config PATH` overrides. Missing file
= all defaults (the previous hardcoded behavior). See
[chapter-marker.toml.example](chapter-marker.toml.example).

Configurable: `pad_url`, `nextcloud_remote`, `workdir` (where chunk dir,
metadata and chapters file go), `stt.engines` (feature flags: `whisper`,
`mistral`, `audiocpp-<model>`), `stt.whisper_model`, `stt.mistral` (`api_url`,
`model`, `apikey_env`) and `stt.audiocpp` (`api_url`, `models`). Secrets stay
in `.env`; `apikey_env` only names the env var.

## Engines

- **whisper** (openai-whisper, `small`) and **mistral** (voxtral API) run
  in-process; results are stored per engine under `text["<engine>-<model>"]`
  in `<SHOW>.json`, so each engine can be re-run independently.
- **audiocpp** engines: any model served by a remote audio.cpp server
  (OpenAI-compatible `POST /v1/audio/transcriptions`), configured via
  `stt.audiocpp.api_url` / `stt.audiocpp.models`; engine names are
  `audiocpp-<model>` (default endpoint: `audio.euer.syntax-fehler.de` on omo).
  With audiocpp engines the pipeline needs no local GPU for STT.

## E2E test

`scripts/test-e2e.sh` runs the full pipeline (split → STT via the real
audio.cpp + mistral endpoints → chapters) on a 30 s sample in a temp dir.
Generate the sample once (gitignored):

```sh
ffmpeg -i BGT392_local.flac -t 30 -ar 16000 -ac 1 e2e_sample.wav
```

Requires euer connectivity (audio endpoint) and `MISTRAL_APIKEY` in `.env`.
Exits non-zero on any missing artifact or empty transcript.

## Layout

- `scripts/chapter-marker` — CLI orchestrator (docopt); loads `chapter-marker.toml`/`.json` config
- `chapter-marker.toml.example` — documented config defaults
- `scripts/split-voice.py` — silence splitting
- `scripts/chunks2text.py` — STT engines + per-engine resume
- `scripts/text2chapters.py` — chapter heuristic (state machine over transcripts)
- `flake.nix` — declarative python env (python313 + torch/torchaudio/whisper/
  speechrecognition/pydub/docopt + silero fork) and the `chapter-marker` wrapper