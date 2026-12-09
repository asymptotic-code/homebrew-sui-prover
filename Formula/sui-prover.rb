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

  def install
    system "cargo", "install", "--locked", "--path", "./crates/sui-prover"

    libexec.install "target/release/sui-prover"

    ENV.prepend_path "PATH", formula_opt_bin("dotnet@8")
    ENV["DOTNET_ROOT"] = formula_opt_libexec("dotnet@8")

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
  end

  def caveats
    <<~EOS
      The formal verification toolchain has been installed.
    EOS
  end

  test do
    system "z3", "--version"
    system "#{bin}/sui-prover", "--version"
  end
end
