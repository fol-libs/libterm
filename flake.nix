{
  description = "libterm FOL development shell";

  nixConfig = {
    extra-substituters = [ "https://cache.bresilla.com/bresilla" ];
    extra-trusted-public-keys = [
      "bresilla:zsecaZYIrjCJQS4AuGPmEVU5PRkiMmB/Mds3KaCzTvE="
    ];
  };

  inputs = {
    fol.url = "github:fol-lang/fol/v0.11.1";
    nixpkgs.follows = "fol/nixpkgs";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    { nixpkgs, flake-utils, fol, ... }:
    flake-utils.lib.eachSystem [ "x86_64-linux" ] (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
        };

        nativeLibs = with pkgs; [
          freetype
          harfbuzz
          fontconfig.lib
          libglvnd
          mesa
          libgbm
          libdrm
          zlib
          libjpeg_turbo
        ];

        pkgConfigDeps = with pkgs; [
          freetype.dev
          harfbuzz.dev
          fontconfig.dev
          libglvnd.dev
          libgbm
          libdrm.dev
          zlib.dev
          libjpeg_turbo.dev
        ];
      in
      {
        devShells.default = pkgs.mkShell {
          packages = [
            fol.packages.${system}.default
            pkgs.git-cliff
            pkgs.clang
            pkgs.mold
            pkgs.pkg-config
            pkgs.fontconfig.bin
          ] ++ pkgConfigDeps ++ nativeLibs;

          MUSL_CC = pkgs.pkgsMusl.stdenv.cc;
          MUSL_CLANG = pkgs.musl.dev;

          PKG_CONFIG_PATH = pkgs.lib.makeSearchPath "lib/pkgconfig" pkgConfigDeps;
          LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath nativeLibs;
          __EGL_VENDOR_LIBRARY_DIRS = "${pkgs.mesa}/share/glvnd/egl_vendor.d";
          LIBGL_DRIVERS_PATH = "${pkgs.mesa}/lib/dri";
          GBM_BACKENDS_PATH = "${pkgs.mesa}/lib/gbm";
        };
      }
    );
}
