{
  description = "Chapter Marker v3 — speech-to-text pipeline";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable-small";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgsRaw = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
          config.allowUnsupportedSystem = true;
          # silero STT runs on cuda (chunks2text device = torch.device('cuda'));
          # without this flag the torch build has no libtorch_cuda.
          # CUDA 12.6, not the 13.x default: CUDA 13 dropped sm_61, and this
          # GPU is a Pascal MX330 (CC 6.1). One arch only — the default
          # multi-arch nvcc build takes ~10 h on this laptop.
          config.cudaSupport = true;
          config.cudaCapabilities = [ "6.1" ];
          # Make the 12.6 set the *default* cudaPackages so every consumer
          # (torch, triton-cuda, …) resolves the same set; the overlay is
          # applied before all-packages.nix builds the versioned sets.
          overlays = [ (final: prev: { cudaPackages = prev.cudaPackages_12_6; }) ];
        };
        # cuda-modules bug: libcudla ships only linux-aarch64 (Jetson) in the
        # cuda manifest, so on x86_64 src evaluates to null and unpackPhase
        # dies ("variable $src ... should point to the source"). tensorrt
        # depends on it on every platform; give x86_64 a dummy source and
        # skip the empty-output check. The cuda set is a fixed point without
        # overrideScope, so override the attribute at the top level.
        fakeLibcudla = pkgsRaw.cudaPackages_12_6.libcudla.overrideAttrs (_: {
          src = pkgsRaw.runCommand "fake" { } "mkdir -p $out/x";
          doInstallCheck = false;
        });
        # libnvshmem needs __match_all_sync / __half atomicAdd, which sm_61
        # lacks. The fatbin is only device code; the GPU runs sm_61 kernels
        # selected at runtime, and the library links fine. Build for sm_75.
        nvshmemSm75 = pkgsRaw.cudaPackages_12_6.libnvshmem.overrideAttrs (old: {
          cmakeFlags = (old.cmakeFlags or [ ]) ++ [ "-DCMAKE_CUDA_ARCHITECTURES=75" ];
        });
        pkgs = pkgsRaw // {
          cudaPackages_12_6 = pkgsRaw.cudaPackages_12_6 // {
            libcudla = fakeLibcudla;
            libnvshmem = nvshmemSm75;
          };
          cudaPackages = pkgsRaw.cudaPackages_12_6 // {
            libcudla = fakeLibcudla;
            libnvshmem = nvshmemSm75;
          };
        };
        # cuda-modules backendStdenv caps host gcc at 13 for CUDA 12.6, but
        # the default stdenv is gcc 16 -> force the newest compatible stdenv.
        stdenv = pkgs.gcc13Stdenv;
        # python 3.12, not 3.14: speech_recognition imports stdlib `aifc`,
        py = pkgs.python312;
        pyPkgs = py.pkgs;
        # torch must be built against the CUDA 12.6 package set (see overlay
        # above): cudaSupport is passed explicitly because the python-packages
        # callPackage scope does not see this flake's config.cudaSupport.
        cudaPkgs = pkgs.cudaPackages_12_6;
        torch = pyPkgs.torch.override {
          cudaSupport = true;
          cudaPackages = cudaPkgs;
        };
        torchaudio = pyPkgs.torchaudio.override { inherit torch; };
        parakeetModel = pkgs.callPackage ./nix/parakeet-model.nix { };
        cohereModel = pkgs.callPackage ./nix/cohere-model.nix { };
        overrides = pkgs.callPackage ./nix/python-overrides.nix { inherit pkgs; };
        silero = pyPkgs.buildPythonPackage {
          pname = "silero";
          version = "0.4.1";
          src = pkgs.fetchFromGitHub {
            owner = "makefu";
            repo = "silero-models";
            rev = "7d51338";
            hash = "sha256-o8UI0TUXY7iTudgd3FRFxZY34i7Cxip4hT1a8mkW9Y0";
          };
          format = "pyproject";
          nativeBuildInputs = [ pyPkgs.setuptools ];
          propagatedBuildInputs = [ pyPkgs.torch pyPkgs.torchaudio pyPkgs.pyyaml pyPkgs.omegaconf ];
          doCheck = false;
        };
        env = pkgs.buildEnv {
          name = "chapter-marker-v3";
          paths = [
            py
            # torch/transformers/speechrecognition runtime deps: buildEnv does
            # not follow propagatedBuildInputs, so list them explicitly.
            pyPkgs.typing-extensions
            pyPkgs.numpy
            pyPkgs.sympy
            pyPkgs.networkx
            pyPkgs.filelock
            pyPkgs.jinja2
            pyPkgs.fsspec
            torch
            torchaudio
            pyPkgs.safetensors
            # cohere engine needs transformers >= 5.27 (cohere_asr_v2); nixpkgs
            # ships 5.22.1. See nix/python-overrides.nix for the override chain.
            overrides.transformers
            pyPkgs.tokenizers
            pyPkgs.regex
            pyPkgs.tqdm
            pyPkgs.packaging
            pyPkgs.huggingface-hub
            pyPkgs.openai-whisper
            pyPkgs.tiktoken
            pyPkgs.numba
            pyPkgs.llvmlite
            pyPkgs.msgpack
            pyPkgs.decorator
            pyPkgs.more-itertools
            pyPkgs.librosa
            pyPkgs.audioread
            pyPkgs.pooch
            pyPkgs.platformdirs
            pyPkgs.lazy-loader
            pyPkgs.soxr
            pyPkgs.soundfile
            pyPkgs.scipy
            pyPkgs.scikit-learn
            pyPkgs.joblib
            pyPkgs.threadpoolctl
            pyPkgs.omegaconf
            pyPkgs.antlr4-python3-runtime
            pyPkgs.speechrecognition
            pyPkgs.pydub
            pyPkgs.docopt
            pyPkgs.requests
            pyPkgs.urllib3
            pyPkgs.certifi
            pyPkgs.idna
            pyPkgs.charset-normalizer
            pyPkgs.pyyaml
            silero
          ];
        };
        cli = pkgs.writeShellScriptBin "chapter-marker" ''
          export PYTHONPATH="${env}/${py.sitePackages}"
          export PARAKEET_MODEL_PATH="${parakeetModel}"
          export COHERE_MODEL_PATH="${cohereModel}"
          export HF_HUB_OFFLINE=1
          export TRANSFORMERS_OFFLINE=1
          exec ${py.interpreter} "${self}/scripts/chapter-marker" "$@"
        '';
      in
      {
        packages.default = cli;
        packages.env = env;
        devShells.default = pkgs.mkShell {
          packages = [ env ];
          shellHook = ''
            export PYTHONPATH="${env}/${py.sitePackages}"
            export PARAKEET_MODEL_PATH="${parakeetModel}"
            export COHERE_MODEL_PATH="${cohereModel}"
            export HF_HUB_OFFLINE=1
            export TRANSFORMERS_OFFLINE=1
          '';
        };
      });
}