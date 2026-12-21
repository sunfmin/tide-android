///|
/// The binary built for native: the path of its executable.
async fn binary() -> String {
  let built = @process.run(
    "moon",
    ["build", "--target", "native", "cmd/main"],
    stdout=Collect,
    stderr=Collect,
  )
  let path = built
    .stdout_text()
    .split("\n")
    .filter_map(line => {
      let line = line.trim()
      if line.has_suffix("main.exe") {
        line.split(" ").to_array().last().map(path => path.to_owned())
      } else {
        None
      }
    })
  guard path.next() is Some(path) else {
    fail("`moon build` named no main.exe: \{built.stdout_text()}")
  }
  path
}

///|
/// What the real binary answers `args`: its exit code, stdout and stderr.
/// `exe` is the binary already built, when a test has it.
async fn run(args : Array[String], exe? : String) -> (Int32, String, String) {
  let exe = match exe {
    Some(exe) => exe
    None => binary()
  }
  let ran = @process.run(
    exe,
    args,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  (ran.exit_code, ran.stdout_text(), ran.stderr_text())
}

///|
async test "doctor answers its findings, exit 0" {
  let (code, out, err) = run(["doctor"])
  assert_eq((code, err), (0, ""))
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  assert_true(answer is Doctor(..))
}

///|
async test "--version names the binary and its stamped version" {
  let (code, out, err) = run(["--version"])
  assert_eq((code, err), (0, ""))
  assert_true(out.has_prefix("\{@core.binary} 0.7.0"), msg=out)
}

///|
async test "--help answers the manual's index" {
  let (code, out, err) = run(["--help"])
  assert_eq((code, err), (0, ""))
  assert_eq(out, manual().index())
}

///|
async test "a command there is not is refused: usage, exit 2" {
  let (code, out, err) = run(["nosuch"])
  assert_eq((code, err), (2, ""))
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  guard answer is Refused(faults~, ..) && faults.length() == 1 else {
    fail("not one fault: \{out}")
  }
  assert_eq(faults[0].code, Usage)
  assert_eq(
    faults[0].fix,
    "run `\{@core.binary} --help`, then the command with what it takes",
  )
}

///|
async test "a command given an argument it does not take is refused: its own --help, in message and fix" {
  let (code, out, err) = run(["help", "--bogus"])
  assert_eq((code, err), (2, ""))
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  guard answer is Refused(faults~, ..) && faults.length() == 1 else {
    fail("not one fault: \{out}")
  }
  let help = "run `\{@core.binary} help --help`"
  assert_eq(faults[0].code, Usage)
  assert_eq(faults[0].fix, "\{help}, then the command with what it takes")
  assert_true(faults[0].message.contains(help), msg=out)
}

///|
test "the manual is whole" {
  @help.check(manual())
}

///|
/// The core's `Request`, as committed: generated from the manual, whose one
/// writer is the test below.
let request_path : String = "core/request.mbt"

///|
/// The command that writes `core/request.mbt` again from the manual.
let rewrite : String = "TIDE_ANDROID_REQUEST=write moon test --target native -p tide-android/cmd/main"

///|
async test "core/request.mbt is what the manual generates" {
  let generated = manual().request_source(rewrite~)
  if @env.get_env_var("TIDE_ANDROID_REQUEST") == Some("write") {
    @fs.write_text(request_path, generated)
  }
  // The skeleton's header, while it heads the file, is the skeleton's own
  // line, not the manual's.
  let committed = @fs.read_text(request_path)
  let committed = match committed.split_once("\n\n") {
    Some((first, rest)) if first.has_prefix("// tide-cli skeleton ") &&
      !first.contains("\n") => rest.to_owned()
    _ => committed
  }
  assert_true(
    committed == generated,
    msg="\{request_path} is not what the manual generates: run `\{rewrite}`",
  )
}

///|
test "both native starters share one request with Views as the default" {
  let old : @core.Request = @json.from_json({ "command": "new", "dir": "Walk" })
  assert_eq(
    old,
    @core.Request::New(dir="Walk", ui="auto", template="walk", id=""),
  )
  let compose = @core.Request::New(
    dir="My App",
    template="todo",
    ui="compose",
    id="org.example.walk",
  )
  let decoded : @core.Request = @json.from_json(ToJson::to_json(compose))
  assert_eq(decoded, compose)
}

///|
test "device options are optional and survive request JSON" {
  let request = @core.Request::Device(
    dir="Two words",
    serial="host:1234",
    baseline="results/first",
    orientation="landscape",
    variant="dark",
  )
  let decoded : @core.Request = @json.from_json(ToJson::to_json(request))
  assert_eq(decoded, request)
  let empty : @core.Request = @json.from_json({
    "command": "device",
    "dir": "Walk",
  })
  assert_eq(
    empty,
    @core.Request::Device(
      dir="Walk",
      serial="",
      baseline="",
      orientation="system",
      variant="system",
    ),
  )
}

///|
test "device answers include both reports, frame count and a distinct mismatch code" {
  let result = @core.Answer::Tested(
    report="test/report.json",
    gallery="test/index.html",
    frames=13,
  )
  let decoded : @core.Answer = @json.from_json(ToJson::to_json(result))
  assert_eq(decoded, result)
  assert_eq(result.exit_code().get(), 0)
  let failure = @core.Answer::refuse(
    DeviceFailure,
    "unexpected page",
    "inspect the report",
  )
  assert_eq(failure.exit_code().get(), 1)
  assert_true(ToJson::to_json(failure).stringify().contains("device_failed"))
}
