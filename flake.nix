{
  description = "Chapter Marker v3 — speech-to-text pipeline";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable-small";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };
        # python 3.13: speech_recognition imports stdlib aifc/audioop (removed
        # in 3.13); nixpkgs' speechrecognition 3.18 pulls the standard-aifc /
        # audioop-lts shims on >=3.13, so 3.13 works without the py312 CUDA
        # stack the old flake needed.
        py = pkgs.python313;
        pyPkgs = py.pkgs;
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
        # buildEnv does not follow propagatedBuildInputs, so the full runtime
        # closure is listed explicitly. rclone/ffmpeg/curl are CLI phase tools.
        env = pkgs.buildEnv {
          name = "chapter-marker-v3";
          paths = [
            py
            # buildEnv does not follow propagatedBuildInputs: the full runtime
            # closure of every import in the pipeline scripts is listed here.
            # Core imports:
            pyPkgs.numpy
            pyPkgs.torch
            pyPkgs.torchaudio
            pyPkgs.openai-whisper
            pyPkgs.speechrecognition
            pyPkgs.pydub
            pyPkgs.docopt
            pyPkgs.pyyaml
            pyPkgs.requests
            silero
            # silero deps:
            pyPkgs.omegaconf
            pyPkgs.antlr4-python3-runtime
            # requests deps:
            pyPkgs.urllib3
            pyPkgs.certifi
            pyPkgs.charset-normalizer
            pyPkgs.idna
            # torch/torchaudio deps:
            pyPkgs.typing-extensions
            pyPkgs.sympy
            pyPkgs.networkx
            pyPkgs.filelock
            pyPkgs.jinja2
            pyPkgs.fsspec
            pyPkgs.torchcodec
            # openai-whisper deps:
            pyPkgs.tiktoken
            pyPkgs.blobfile
            pyPkgs.regex
            pyPkgs.tqdm
            pyPkgs.more-itertools
            pyPkgs.numba
            pyPkgs.llvmlite
            # speechrecognition deps:
            pyPkgs.standard-aifc
            pyPkgs.standard-chunk
            pyPkgs.standard-sunau
            # pydub/speechrecognition need the audioop shim on py3.13:
            pyPkgs.audioop-lts
            # librosa (torchaudio audio backend) deps:
            pyPkgs.librosa
            pyPkgs.soundfile
            pyPkgs.soxr
            pyPkgs.cffi
            pyPkgs.pycparser
            pyPkgs.scipy
            pyPkgs.scikit-learn
            pyPkgs.joblib
            pyPkgs.threadpoolctl
            pyPkgs.narwhals
            pyPkgs.pooch
            pyPkgs.platformdirs
            pyPkgs.packaging
            pyPkgs.lazy-loader
            pyPkgs.msgpack
            pyPkgs.decorator
            # CLI phase tools:
            pkgs.rclone
            pkgs.ffmpeg
            pkgs.curl
          ];
        };
        # The pipeline scripts live in the repo (scripts/); run them from the
        # checkout. .env (MISTRAL_APIKEY) is sourced from the CWD, matching the
        # old doit.sh behavior.
        cli = pkgs.writeShellScriptBin "chapter-marker" ''
          export PATH="${env}/bin:$PATH"
          export PYTHONPATH="${env}/${py.sitePackages}"
          test -f .env && . ./.env || true
          exec ${py.interpreter} "${self}/scripts/chapter-marker" "$@"
        '';
      in
      {
        packages.default = cli;
        packages.env = env;
        devShells.default = pkgs.mkShell {
          # env provides the python runtime + libs; cli provides the
          # chapter-marker bin on PATH (direnv loads this shell).
          packages = [ env cli ];
          shellHook = ''
            export PATH="${env}/bin:$PATH"
            export PYTHONPATH="${env}/${py.sitePackages}"
          '';
        };
      });
}