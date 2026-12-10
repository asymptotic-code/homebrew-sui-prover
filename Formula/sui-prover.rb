class SuiProver < Formula
  desc "Prover - a tool for verifying Move smart contracts on the Sui blockchain"
  homepage "https://github.com/asymptotic-code/sui"
  license "Apache-2.0"
  revision 1

  stable do
    depends_on "dotnet@8"
    url "https://github.com/asymptotic-code/sui-prover.git", revision: "d4a6a9ede3f0334cccb265ce17034bf3e6a7f537"
    version "3.1.1"
    resource "boogie" do
      url "https://github.com/asymptotic-code/boogie.git", revision: "b104805d9070f99a0b494b7760f82a274926c171"
    end
  end

  bottle do
    root_url "https://github.com/asymptotic-code/homebrew-sui-prover/releases/download/sui-prover-3.1.1"
    sha256 arm64_tahoe:   "1831ef018a082014e6387edafa17aa065f9ac4c2aee2190976ce2a286347bcb5"
    sha256 arm64_sequoia: "88683ff8077f1a152efae799b7c96d1bffd0e1367b0fa22bb8eef69786ff4167"
    sha256 x86_64_linux:  "46ac9180129fa90aa503dbbf6e61ec51b951cbae74c5cccf3b8123807b4a2267"
  end

  head "https://github.com/asymptotic-code/sui-prover.git", branch: "main" do
    depends_on "dotnet@8"
    resource "boogie" do
      url "https://github.com/asymptotic-code/boogie.git", branch: "master", using: :git
    end
  end

  depends_on "cmake" => :build
  depends_on "python@3.15" => :build
  depends_on "rust" => :build
  depends_on "openssl@3"
  depends_on "zstd"

  # The Lean toolchain the Lean backend's generated projects and vendored libraries are pinned to.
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

  # z3 is pinned: every 5.x release so far times out on specs 4.15.4 proves in seconds
  # (asymptotic-code/sui-prover#632), and Homebrew's z3 follows the latest release.
  resource "z3" do
    url "https://github.com/Z3Prover/z3/archive/refs/tags/z3-4.15.4.tar.gz"
    sha256 "dae526252cb0585c8c863292ebec84cace4901a014b190a73f14087dd08d252b"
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

    resource("z3").stage do
      args = %w[
        -DZ3_BUILD_LIBZ3_SHARED=OFF
        -DZ3_BUILD_EXECUTABLE=ON
        -DZ3_BUILD_TEST_EXECUTABLES=OFF
        -DZ3_BUILD_PYTHON_BINDINGS=OFF
        -DZ3_BUILD_DOTNET_BINDINGS=OFF
        -DZ3_BUILD_JAVA_BINDINGS=OFF
        -DZ3_INCLUDE_GIT_DESCRIBE=OFF
        -DZ3_INCLUDE_GIT_HASH=OFF
        -DZ3_USE_LIB_GMP=OFF
      ]
      system "cmake", "-S", ".", "-B", "build", *args, *std_cmake_args
      system "cmake", "--build", "build"
      (libexec/"z3/bin").install "build/z3"
    end

    resource("boogie").stage do
      system "dotnet", "build", "Source/Boogie.sln", "-c", "Release"
      libexec.install Dir["Source/BoogieDriver/bin/Release/net8.0/*"]
      bin.install_symlink libexec/"BoogieDriver" => "boogie"
    end

    # sui-prover --backend lean reads its Lean model library from SUI_LEAN_LEMMAS_DIR,
    # finds the vendored Lean libraries beside it, and runs the lake it finds on PATH.
    # Homebrew rewrites the install name of every library in the keg, and Lean's prebuilt
    # libraries have no header room for that. The keg keeps Lean's release archive, and
    # post_install_steps unpack it at the path the libraries below are built with.
    lean = resource("lean")
    lean.stage { (libexec/"lean").install Dir["*"] }
    cp lean.cached_download, libexec/"lean.tar.zst"
    data = libexec/"share/sui-lean"
    data.install "crates/lean-pipeline/lemmas", "vendor"

    tools = "#{libexec}/lean/bin:#{libexec}/z3/bin"
    with_env(PATH: "#{tools}:#{ENV["PATH"]}", SUI_LEAN_LEMMAS_DIR: data/"lemmas") do
      %w[batteries aesop lean-auto].each do |package|
        cd(data/"vendor"/package) { system libexec/"lean/bin/lake", "build" }
      end
      system libexec/"sui-prover", "--backend", "lean", "--build-olean-seed", data/"olean-seed"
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

    (bin/"sui-prover").write_env_script libexec/"sui-prover", {
      PATH:                "#{tools}:$PATH",
      DOTNET_ROOT:         formula_opt_libexec("dotnet@8"),
      BOOGIE_EXE:          bin/"boogie",
      Z3_EXE:              libexec/"z3/bin/z3",
      SUI_LEAN_LEMMAS_DIR: data/"lemmas",
      SUI_LEAN_OLEAN_SEED: data/"olean-seed",
    }
  end

  post_install_steps do
    run "unpack-lean", base: :libexec
  end

  def caveats
    <<~EOS
      The formal verification toolchain has been installed: sui-prover with its
      Boogie backend (z3 4.15.4) and its Lean backend (--backend lean, Lean 4.32.2).
    EOS
  end

  test do
    assert_match "4.15.4", shell_output("#{libexec}/z3/bin/z3 --version")
    system "#{bin}/sui-prover", "--version"
    assert_match "4.32.2", shell_output("#{libexec}/lean/bin/lean --version")
    assert_path_exists libexec/"share/sui-lean/olean-seed/.lake/build/lib/lean"
  end
end
