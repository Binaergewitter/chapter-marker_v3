# Python dependency overrides needed for the parakeet/cohere STT engines.
#
# Why overrides instead of plain nixpkgs packages:
# - transformers 5.27.1 is the first release with cohere_asr_v2 support
#   (nixpkgs ships 5.22.1: parakeet OK, cohere missing).
# - transformers 5.27.1 hard-requires kernels >=0.19.1,<0.20 at runtime-dep
#   check; nixpkgs ships kernels 0.17.2.
# - kernels 0.19.3 requires maturin >=1.16 (nixpkgs ships 1.15) and its
#   aws-lc-sys 0.45 dependency insists on a system AWS-LC install.
#
# All hashes/recipes verified by building each derivation on Mic92's nixpkgs
# (2026-12-22). The aws-lc sysroot merges lib + openssl headers + the rust
# bindings file that aws-lc-sys 0.45 looks for under share/rust/.
{ lib, pkgs }:

let
  py = pkgs.python3;
  inherit (pkgs) rustPlatform;

  # kernels 0.19.3 pulls aws-lc-sys 0.45, which refuses to build from source
  # when AWS_LC_SYS_USE_SYSTEM=1 unless it finds libs, headers AND pregenerated
  # rust bindings in one directory tree. nixpkgs splits those across the out
  # and dev outputs of aws-lc, so merge them.
  awsLcSysroot = pkgs.runCommand "aws-lc-sysroot" { } ''
    mkdir -p $out/lib $out/include/openssl $out/share/rust
    cp -r ${pkgs.lib.getLib pkgs.aws-lc}/lib/* $out/lib/
    cp -r ${pkgs.lib.getDev pkgs.aws-lc}/include/aws-lc/openssl/* $out/include/openssl/
    cp ${pkgs.lib.getDev pkgs.aws-lc}/share/rust/aws_lc_bindings.rs $out/share/rust/
  '';

  # maturin 1.16.0: kernels' pyproject.toml requires maturin>=1.16,<2.
  maturin16 = rustPlatform.buildRustPackage {
    pname = "maturin";
    version = "1.16.0";
    src = pkgs.fetchFromGitHub {
      owner = "PyO3";
      repo = "maturin";
      tag = "v1.16.0";
      hash = "sha256-Bqqq+oVivqrpbEXoWRwMQ6slefnPcEGSnLRXy5SIyys=";
    };
    cargoHash = "sha256-Ch2FOMk7KkZrb+iqJeUI0NfHltEI2sXpGkT0m6jnbp0=";
    nativeBuildInputs = [ pkgs.pkg-config ];
    buildInputs = [ pkgs.zstd ];
    doCheck = false;
  };

  # Same hook as nixpkgs, but with maturin 1.16 on PATH instead of 1.15.
  # Without this the build silently uses 1.15 and fails on the pyo3 config
  # file write (a 1.15 regression with abi3 + this layout).
  maturinHook = rustPlatform.maturinBuildHook.overrideAttrs (old: {
    propagatedBuildInputs = [ maturin16 ]
      ++ (builtins.filter (x: (x.pname or "") != "maturin") old.propagatedBuildInputs);
  });

  kernels = py.pkgs.kernels.overridePythonAttrs (old: {
    version = "0.19.3";
    src = pkgs.fetchFromGitHub {
      owner = "huggingface";
      repo = "kernels";
      rev = "e847829ae95a1231f087264df8d68ffc9fae3982";
      hash = "sha256-gIRnq2hT0tBBJcuhiKJmnB8a1yxiEXaQQLvyl0m7nwg=";
    };
    cargoDeps = rustPlatform.fetchCargoVendor {
      pname = "kernels";
      version = "0.19.3";
      src = pkgs.fetchFromGitHub {
        owner = "huggingface";
        repo = "kernels";
        rev = "e847829ae95a1231f087264df8d68ffc9fae3982";
        hash = "sha256-gIRnq2hT0tBBJcuhiKJmnB8a1yxiEXaQQLvyl0m7nwg=";
      };
      sourceRoot = "source/kernels";
      cargoRoot = "..";
      hash = "sha256-PzdAs5p9gnD8Sd2npCehdkSrV1tSlrlck72zFedQTTU=";
    };
    nativeBuildInputs = [ maturinHook ]
      ++ (builtins.filter (x: (x.pname or "") != "maturin-build-hook.sh") old.nativeBuildInputs);
    buildInputs = [ pkgs.aws-lc ];
    env.AWS_LC_SYS_USE_SYSTEM = "1";
    env.AWS_LC_SYS_SYSTEM_DIR = "${awsLcSysroot}";
    # The source tree is read-only in the sandbox; keep cargo's target dir
    # (and maturin's pyo3 config, written next to it) in the writable tmpdir.
    env.CARGO_TARGET_DIR = "$TMPDIR/target";
    preBuild = "mkdir -p $TMPDIR/target/maturin";
  });

  transformers = py.pkgs.transformers.overridePythonAttrs (old: {
    version = "5.27.1";
    src = pkgs.fetchFromGitHub {
      owner = "huggingface";
      repo = "transformers";
      rev = "7c10499824af65dad91c0f7e0122ab6282d5994c";
      hash = "sha256-UB1IoESLyk5y36ghjG7jCWLvs5k/7rlIybh6XYPB/88=";
    };
    dependencies = old.dependencies ++ [ kernels ];
  });
in
{
  inherit py maturin16 maturinHook awsLcSysroot kernels transformers;
}