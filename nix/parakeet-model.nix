# Parakeet TDT 0.6b v3 weights for transformers inference (nvidia/parakeet-tdt-0.6b-v3, CC-BY-4.0).
# Pinned HF revision; only the six files AutoProcessor/AutoModelForTDT need.
{ lib, fetchurl, linkFarm }:

let
  rev = "541d1f99c6b0c3cd0b11a95167540bb8edefd82b";
  base = "https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3/resolve/${rev}";
  file = name: hash: fetchurl { url = "${base}/${name}"; inherit hash; };
in
linkFarm "parakeet-tdt-0.6b-v3" [
  { name = "config.json";            path = file "config.json"            "sha256-50e4Xhvf0wDIuKxjusjdUiH4/pvCdbSNBsc1/NaXG24="; }
  { name = "generation_config.json"; path = file "generation_config.json" "sha256-sUHebsbX+YLs4T+Y9gTj/hgH6pwOg5GF0KtwZGBCCdA="; }
  { name = "model.safetensors";      path = file "model.safetensors"      "sha256-OiAmNmGIyMaFmO27/5L40RWQoI4K4uZ3VUTnsH1qXhE="; }
  { name = "processor_config.json";  path = file "processor_config.json"  "sha256-g0apOjuYf6HexXp48EXNCBfSF4ZYmloJa0GlekRv0dc="; }
  { name = "tokenizer.json";         path = file "tokenizer.json"         "sha256-vTIbCWgyo/JwvTsqiII5V5IPGlxa2nERSibqcp0MvpE="; }
  { name = "tokenizer_config.json";  path = file "tokenizer_config.json"  "sha256-Cy/gA3WZ7jNfC5cvpoK/Ds505Mz+x1XLfao0BdPT6HQ="; }
]