{
  description = "Tools for working on File-Bridge";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];
      each = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs {
        inherit system;
        # Claude Code is not open source, so Nix has to be told it is allowed.
        config.allowUnfreePredicate = p: nixpkgs.lib.getName p == "claude-code";
      }));
    in
    {
      devShells = each (pkgs:
        let
          inherit (pkgs) lib;
          inherit (pkgs.stdenv.hostPlatform) isLinux isDarwin;

          python = pkgs.python3.withPackages (p: [
            p.pyyaml # checks the workflow files
            p.pbxproj # checks the Xcode project
            p.pillow # screenshot sheets
            p.cairocffi # draws the app icon
            p.playwright # tests the bridge's setup page
          ]);

          tools = [
            # Project and GitHub
            pkgs.git
            pkgs.gh
            pkgs.actionlint
            pkgs.jq
            pkgs.curl
            pkgs.unzip
            pkgs.zip

            # Scripts and tests. The Swift tests call python3 and openssl.
            python
            pkgs.openssl
            pkgs.nodejs

            # The agents that connect to the bridge
            pkgs.claude-code
            pkgs.codex

            # The Linux emulator. It builds and runs on ARM64 only.
            pkgs.meson
            pkgs.ninja
            pkgs.pkg-config
            pkgs.lld
            pkgs.llvm
            pkgs.perl
            pkgs.ripgrep
            pkgs.coreutils

            # tools/insncheck: builds its ARM64 test with zig, runs it in qemu on other computers
            pkgs.zig
          ] ++ lib.optionals isLinux [ pkgs.qemu-user ];

          # On a Mac, Swift and Clang come from Xcode, which Nix cannot provide.
          swift = lib.optionals isLinux [ pkgs.swift pkgs.swiftPackages.swiftpm ];

          shell = if isLinux then pkgs.mkShell.override { stdenv = pkgs.swiftPackages.stdenv; } else pkgs.mkShellNoCC;
        in
        {
          default = shell {
            packages = tools ++ swift;
            buildInputs = [ pkgs.sqlite pkgs.libarchive ];

            PLAYWRIGHT_BROWSERS_PATH = "${pkgs.playwright-driver.browsers}";
            PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "true";

            shellHook = lib.optionalString isDarwin ''
              # Let xcodebuild find Xcode instead of Nix's own SDK.
              unset SDKROOT DEVELOPER_DIR
            '';
          };
        });
    };
}
