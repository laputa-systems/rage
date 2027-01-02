##! Build one rage release target, and with --test run rage's tests for it. Run it with bootstrap/buildlib-tasks.
const RELEASE = ["build", "--locked", "--profile", "dist", "-p", "rage", "-Z", "build-std=std", "-Z", "build-std-features="]
# The plugin round trip runs this example from beside the rage that the tests build.
const PLUGIN = ["build", "--locked", "--quiet", "--release", "-p", "age-plugin", "--example", "age-plugin-unencrypted"]
const TEST = ["test", "--locked", "--quiet", "--release", "-p", "rage"]

proc run_program(program: Str, arguments: List[Str]) -> Result[Unit, Error] {
  let status = process.run(process.command_argv(program, arguments))?
  exit status.shell_code()? unless status.ok
}

# Cargo for a Linux target that links the Crabc libc pinned in crabc.lock.json.
proc crabc_cargo(target: Str, options: List[Str], arguments: List[Str]) -> Result[Unit, Error] {
  let entry = f"{env.get("XSH_MODULE_PATH")?}/crabc_cargo.xsh"
  let xsh = p"/proc/self/exe".readlink()?.display()
  let pins = ["--lock", "tasks/crabc.lock.json", "--target", target, "--cache", ".work/crabc"]
  run_program(xsh, ["xsh", entry, "--", "--"] + pins + options + ["--"] + arguments)
}

# The tests run on this machine, so a Linux target must have its architecture.
proc linux_release(target: Str, test: Bool) -> Result[Unit, Error] {
  let binary = f"target/{target}/dist/rage"
  crabc_cargo(target, ["--binary", binary], RELEASE)?
  print fp"{binary}.crabc-link.json".read_text()?
  if test {
    let std = ["-Z", "build-std=std"]
    # The release profile aborts on panic, which a test build of std cannot link.
    env ({CARGO_PROFILE_RELEASE_PANIC: "unwind"}) {
      crabc_cargo(target, [], PLUGIN + std)?
      crabc_cargo(target, [], TEST + std)?
    }
  }
  fp"{binary}".copy(to: fp"rage-{target}-static", overwrite: true)?
}

proc macos_release(target: Str, test: Bool) -> Result[Unit, Error] {
  # This adds to the target's flags in .cargo/config.toml, which RUSTFLAGS would replace.
  env ({CARGO_TARGET_AARCH64_APPLE_DARWIN_RUSTFLAGS: "-Cpanic=abort"}) {
    run_program("cargo", ["cargo", "clean", "-p", "rage", "--profile", "dist", "--target", target])?
    run_program("cargo", ["cargo"] + RELEASE + ["--target", target])?
  }
  if test {
    run_program("cargo", ["cargo"] + PLUGIN)?
    run_program("cargo", ["cargo"] + TEST)?
  }
  fp"target/{target}/dist/rage".copy(to: fp"rage-{target}", overwrite: true)?
}

cli main(target: Str, test: Bool = false) {
  let scratch = fs.cwd()? / ".work/tmp"
  scratch.mkdir(parents: true)?
  env ({TMPDIR: scratch.display()}) {
    if target in ["x86_64-unknown-linux-musl", "aarch64-unknown-linux-musl"] {
      linux_release(target, test)?
    } else if target == "aarch64-apple-darwin" {
      macos_release(target, test)?
    } else {
      fail f"unsupported release target: {target}"
    }
  }
}
