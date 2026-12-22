# Cohere Transcribe 2.0 nano weights for transformers inference
# (CohereLabs/cohere-transcribe-2.0-nano). Pinned HF revision; only the files
# AutoProcessor/AutoModelForSpeechSeq2Seq need (no test audio, no assets).
{ lib, fetchurl, linkFarm }:

let
  rev = "d99838e261282b5198596c33d7a106ca66230ff0";
  base = "https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano/resolve/${rev}";
  file = name: hash: fetchurl { url = "${base}/${name}"; inherit hash; };
  alignmentFarm = linkFarm "alignment_tokenizer" [
    { name = "tokenizer.json";        path = file "alignment_tokenizer/tokenizer.json"        "sha256-+MwEc9bt3zgomiCEw6ErvyEZEf+VgZ/l8+5DwRO7FYc="; }
    { name = "tokenizer_config.json"; path = file "alignment_tokenizer/tokenizer_config.json" "sha256-DGYbivmSdL8wJnN5O46FrpAFDTMKi+Qs8SH2HGTHX2g="; }
  ];
in
linkFarm "cohere-transcribe-2.0-nano" [
  { name = "config.json";             path = file "config.json"             "sha256-JX42gVIO/GccNNwGXLBO/bk8sGiKznZU6iZi5e5QbZU="; }
  { name = "generation_config.json";  path = file "generation_config.json"  "sha256-ZvHHvufBag7Cm2YKnBeGk6o668UntbSUkerlSF+Ue/Q="; }
  { name = "processor_config.json";   path = file "processor_config.json"   "sha256-xri62zm0YhrwNI7fnC/KCI/xeNi25mSTPFAjztSTt3M="; }
  { name = "special_tokens_map.json"; path = file "special_tokens_map.json" "sha256-04WzKxOQMc1wrm1QELatR4A+Tl5nJBio4qEDU+3bCb8="; }
  { name = "tokenizer_config.json";   path = file "tokenizer_config.json"   "sha256-mstIlnb2kz6D8SHLCXTR8FWyg9ylt798mcxkfHlCq8M="; }
  { name = "chat_template.jinja";     path = file "chat_template.jinja"     "sha256-VKNVrso2k3oxUhQPkzFoR0l3F8aL3L1TTsDbFUgSdGw="; }
  { name = "fp8_scales.safetensors";  path = file "fp8_scales.safetensors"  "sha256-ySQZEBMruko178tux+F59lYS1dQmQVe5GAiBDVsyl54="; }
  { name = "model.safetensors";       path = file "model.safetensors"       "sha256-S1m2zscW65iKx+LlGSk9QsXd1sYV9YkUhJUI9tK+3BQ="; }
  { name = "alignment_tokenizer";     path = alignmentFarm; }
]