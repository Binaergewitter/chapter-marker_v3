#!/usr/bin/env bash
# End-to-end smoke test: short sample -> full chapter-marker pipeline with
# the REAL stt endpoints (audio.cpp + mistral). Usage: scripts/test-e2e.sh
set -euo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SAMPLE="$REPO_DIR/e2e_sample.wav"
[ -f "$SAMPLE" ] || { echo "missing $SAMPLE (generate per README)"; exit 1; }

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
cd "$WORKDIR"

cat > chapter-marker.toml <<'EOF'
workdir = "."
[stt]
engines = ["audiocpp-parakeet", "audiocpp-qwen3-asr", "mistral"]
[stt.audiocpp]
api_url = "https://audio.euer.syntax-fehler.de/v1/audio/transcriptions"
models = ["parakeet", "qwen3-asr"]
EOF

cp "$SAMPLE" BGT9999_local.wav    # show derived from BGT<number> prefix;
                                  # extension must match the actual container
# MISTRAL_APIKEY from the repo .env (sourced like the nix wrapper does)
set -a; [ -f "$REPO_DIR/.env" ] && . "$REPO_DIR/.env"; set +a

nix run "$REPO_DIR" -- BGT9999_local.wav

# Assertions
test -f BGT9999.json
python3 - <<'EOF'
import json, sys
meta = json.load(open("BGT9999.json"))
chunks = meta["chunks"]
assert chunks, "no chunks produced"
for name, c in chunks.items():
    for eng in ("audiocpp-parakeet", "audiocpp-qwen3-asr"):
        assert c["text"].get(eng, "").strip(), f"{name}: empty {eng} transcript"
    assert c["text"].get("mistral-voxtral-mini-2602", "").strip(), f"{name}: empty mistral transcript"
print(f"OK: {len(chunks)} chunks transcribed by parakeet + qwen3-asr + mistral")
EOF
test -f BGT9999.chapters.txt
echo "e2e PASS"