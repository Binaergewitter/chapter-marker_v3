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
        # python 3.12, not 3.14: speech_recognition imports stdlib `aifc`,
        # removed in 3.13; pydub needs the `pyaudioop` shim until 3.13.
        py = pkgs.python312;
        pyPkgs = py.pkgs;
        parakeetModel = pkgs.callPackage ./parakeet-model.nix { };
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
            pyPkgs.numpy
            pyPkgs.transformers
            pyPkgs.torch
            pyPkgs.torchaudio
            pyPkgs.openai-whisper
            pyPkgs.speechrecognition
            pyPkgs.pydub
            pyPkgs.docopt
            pyPkgs.pyyaml
            silero
          ];
        };
        script = pkgs.writeShellScriptBin "chunks2text" ''
          export PYTHONPATH="${env}/${py.sitePackages}"
          export PARAKEET_MODEL_PATH="${parakeetModel}"
          export HF_HUB_OFFLINE=1
          export TRANSFORMERS_OFFLINE=1
          exec ${py.interpreter} "''${CHAPTER_MARKER_REPO:-$PWD}/chunks2text.py" "$@"
        '';
      in
      {
        packages.default = env;
        packages.chunks2text = script;
        devShells.default = pkgs.mkShell {
          packages = [ env ];
          shellHook = ''
            export PYTHONPATH="${env}/${py.sitePackages}"
            export PARAKEET_MODEL_PATH="${parakeetModel}"
            export HF_HUB_OFFLINE=1
            export TRANSFORMERS_OFFLINE=1
          '';
        };
      });
}