class SuiProver < Formula
  desc "Prover - a tool for verifying Move smart contracts on the Sui blockchain"
  homepage "https://github.com/asymptotic-code/sui"
  license "Apache-2.0"

  stable do
    depends_on "dotnet@8"
    url "https://github.com/asymptotic-code/sui-prover.git", revision: "ec1fa8482deee1fc0754a53c6a03d72a1ba92e2f"
    version "2.8.6"
    resource "boogie" do
      url "https://github.com/asymptotic-code/boogie.git", revision: "b104805d9070f99a0b494b7760f82a274926c171"
    end
  end

  bottle do
    root_url "https://github.com/asymptotic-code/homebrew-sui-prover/releases/download/sui-prover-2.8.6"
    sha256 cellar: :any_skip_relocation, arm64_tahoe:   "7e420c3460ba58831f311343293ba740d18a4342347d2a4797ac418b90a1c044"
    sha256 cellar: :any_skip_relocation, arm64_sequoia: "ff1a02c62e8174aef43f14f95be5e0c2b1f30d74cca6070cf1f6e64eb30656a9"
    sha256 cellar: :any_skip_relocation, arm64_sonoma:  "b98ae47bfd21491de27d2b28fab368cf71fbc0b80b51e7bf6fe9341d1e6d2c21"
  end

  head "https://github.com/asymptotic-code/sui-prover.git", branch: "main" do
    depends_on "dotnet@8"
    resource "boogie" do
      url "https://github.com/asymptotic-code/boogie.git", branch: "master", using: :git
    end
  end

  depends_on "rust" => :build
  depends_on "openssl@3"
  depends_on "z3"
  depends_on "zstd"

  # The Lean toolchain sui-lean's generated projects and vendored libraries are pinned to.
  on_macos do
    on_arm do
      resource "lean" do
        url "https://github.com/leanprover/lean4/releases/download/v4.32.2/lean-4.32.2-darwin_aarch64.tar.zst"
        sha256 "ea99ead969901b9fe4c7e7bf350b812a0249e9a5cea20474a737c0cc64746bc0"
      end
    end
    on_intel do
      resource "lean" do
        url "https://github.com/leanprover/lean4/releases/download/v4.32.2/lean-4.32.2-darwin.tar.zst"
        sha256 "2ce646cca9cab59886303a74a12e3a53065f851baac7dc8672782cc0c2d3b408"
      end
    end
  end

  on_linux do
    on_arm do
      resource "lean" do
        url "https://github.com/leanprover/lean4/releases/download/v4.32.2/lean-4.32.2-linux_aarch64.tar.zst"
        sha256 "79aee7ec90f721757d43f75d75fe2e659ded07f0b4e5f1569e92ac9a183e3f81"
      end
    end
    on_intel do
      resource "lean" do
        url "https://github.com/leanprover/lean4/releases/download/v4.32.2/lean-4.32.2-linux.tar.zst"
        sha256 "5f2069e6f5db73780f374ccb49ce8ea649aa20a0cebf0116816744c999ce72aa"
      end
    end
  end

  def install
    system "cargo", "install", "--locked", "--path", "./crates/sui-prover"

    libexec.install "target/release/sui-prover"

    ENV.prepend_path "PATH", formula_opt_bin("dotnet@8")
    ENV["DOTNET_ROOT"] = formula_opt_libexec("dotnet@8")
    # The dotnet CLI's first run creates a named lock and its home under $HOME and
    # the runtime dir, which Homebrew's Linux sandbox refuses (NuGet-Migrations).
    ENV["DOTNET_CLI_HOME"] = buildpath
    ENV["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1"
    ENV["XDG_RUNTIME_DIR"] = buildpath
    ENV["NUGET_PACKAGES"] = buildpath/".nuget/packages"

    resource("boogie").stage do
      system "dotnet", "build", "Source/Boogie.sln", "-c", "Release"
      libexec.install Dir["Source/BoogieDriver/bin/Release/net8.0/*"]
      bin.install_symlink libexec/"BoogieDriver" => "boogie"
    end

    (bin/"sui-prover").write_env_script libexec/"sui-prover", {
      DOTNET_ROOT: formula_opt_libexec("dotnet@8"),
      BOOGIE_EXE:  bin/"boogie",
      Z3_EXE:      formula_opt_bin("z3")/"z3",
    }

    # sui-lean finds its Lean model library at <exe>/../share/sui-lean/lemmas and the
    # vendored Lean libraries beside it, and runs the lake it finds on PATH.
    return unless (buildpath/"sui-lean/Cargo.toml").exist?

    system "cargo", "install", *std_cargo_args(root: libexec, path: "sui-lean/crates/sui-lean")

    # Homebrew rewrites the install name of every library in the keg, and Lean's prebuilt
    # libraries have no header room for that. The keg keeps Lean's release archive, and
    # post_install_steps unpack it at the path the libraries below are built with.
    lean = resource("lean")
    lean.stage { (libexec/"lean").install Dir["*"] }
    cp lean.cached_download, libexec/"lean.tar.zst"
    data = libexec/"share/sui-lean"
    data.install "sui-lean/crates/lean-pipeline/lemmas", "sui-lean/vendor"

    tools = "#{libexec}/lean/bin:#{formula_opt_bin("z3")}"
    with_env(PATH: "#{tools}:#{ENV["PATH"]}") do
      %w[batteries aesop lean-auto].each do |package|
        cd(data/"vendor"/package) { system libexec/"lean/bin/lake", "build" }
      end
      system libexec/"bin/sui-lean", "--build-olean-seed", data/"olean-seed"
    end
    rm_r libexec/"lean"
    (libexec/"unpack-lean").write <<~SH
      #!/bin/sh
      set -e
      cd "$(dirname "$0")"
      rm -rf lean
      mkdir lean
      "#{formula_opt_bin("zstd")}/zstd" -dc lean.tar.zst | tar -xf - -C lean --strip-components 1
    SH
    (libexec/"unpack-lean").chmod 0755

    (bin/"sui-lean").write_env_script libexec/"bin/sui-lean", {
      PATH:                "#{tools}:$PATH",
      SUI_LEAN_OLEAN_SEED: data/"olean-seed",
    }
  end

  post_install_steps do
    if_path_exists "unpack-lean", base: :libexec do
      run "unpack-lean", base: :libexec
    end
  end

  def caveats
    <<~EOS
      The formal verification toolchain has been installed: sui-prover (Boogie),
      and sui-lean with Lean 4.32.2.
    EOS
  end

  test do
    system "z3", "--version"
    system "#{bin}/sui-prover", "--version"
    if (libexec/"bin/sui-lean").exist?
      system bin/"sui-lean", "--help"
      assert_match "4.32.2", shell_output("#{libexec}/lean/bin/lean --version")
    end
  end
end
