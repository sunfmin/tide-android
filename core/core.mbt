///|
/// The binary's name, as its messages write it.
pub let binary : String = "tide-android"

///|
/// What `doctor` found, and the line that fixes it.
#derive(Eq, Debug)
pub(all) struct Finding {
  finding : String
  fix : String
}

///|
/// Why `tide-android` refused a command.
#derive(Eq, Debug)
pub(all) enum Refusal {
  /// The arguments do not parse.
  Usage
  Invalid
  Mismatch
  DeviceFailure
  Host
}

///|
/// Every refusal, in the order the manual lists them.
pub fn Refusal::all() -> Array[Refusal] {
  [Usage, Invalid, Mismatch, DeviceFailure, Host]
}

///|
pub impl @help.Table for Refusal with fn code(self) {
  match self {
    Usage => "usage"
    Invalid => "invalid_project"
    Mismatch => "replay_failed"
    DeviceFailure => "device_failed"
    Host => "host_error"
  }
}

///|
pub impl @help.Table for Refusal with fn help(self) {
  match self {
    Invalid => "Project data is missing or invalid."
    Mismatch =>
      "A scenario cannot take the specified action or reaches an unexpected scene."
    DeviceFailure =>
      "The native UI test or screenshot comparison failed. Inspect the saved report."
    Host => "Check filesystem permissions and the required host tools."
    Usage =>
      "The arguments do not parse: the message names what is wrong, and the command's `--help` says what it takes."
  }
}

///|
/// One reason a command was refused: its code, what happened, its fix.
#derive(Eq, Debug)
pub(all) struct Fault {
  code : Refusal
  message : String
  fix : String
}

///|
/// What a command answers: the one JSON object it prints. Its lists are
/// `FixedArray`s: `moon prove` 0.1.20261207 cannot read an `Array` in an
/// enum's payload.
#derive(Eq, Debug)
pub(all) enum Answer {
  /// `doctor`'s answer: each finding with its fix.
  Doctor(findings~ : FixedArray[Finding])
  Project(dir~ : String, scenes~ : Int32, scenarios~ : Int32)
  Replayed(paths~ : FixedArray[Trace])
  Built(apk~ : String, paths~ : FixedArray[Trace])
  Tested(report~ : String, gallery~ : String, frames~ : Int32)
  Stopped(stopped~ : String, requests~ : Int32)
  Recorded(
    mode~ : String,
    app_id~ : String,
    recordings~ : FixedArray[String],
    scenario~ : String,
    steps~ : Int32,
  )
  Previewed(owl~ : String, report~ : String)
  /// A refusal, naming every fault at once.
  Refused(error~ : String, faults~ : FixedArray[Fault])
}

///|
/// An exit code: 0 for an answer, 1 to 125 for a refusal, so it never reads
/// as a signal or a shell's own code. Its one constructor checks the bound.
#derive(Eq, Debug)
pub struct ExitCode {
  code : Int32
}

///|
/// The only way to make an exit code: `moon prove` refuses one past 125.
pub fn ExitCode::new(
  code : Int32,
) -> ExitCode where {
  proof_require: 0 <= code && code <= 125,
} {
  { code, }
}

///|
/// The code, for the process to exit with.
pub fn ExitCode::get(self : ExitCode) -> Int32 {
  self.code
}

///|
/// The exit code a command refused for this reason exits with.
pub fn Refusal::exit_code(
  self : Refusal,
) -> ExitCode where {
  proof_ensure: result => 0 <= result.code && result.code <= 125,
} {
  match self {
    Usage => ExitCode::new(2)
    _ => ExitCode::new(1)
  }
}

///|
/// The answer when the arguments did not parse: `message` says why; its fix
/// points at the help of `command`, the command they name, else the index.
pub fn Answer::usage(message : String, command? : String) -> Answer {
  let help = match command {
    Some(command) => "\{binary} \{command} --help"
    None => "\{binary} --help"
  }
  Answer::refuse(
    Usage,
    message,
    "run `\{help}`, then the command with what it takes",
  )
}

///|
/// The answer refusing for `code`: `message` says what happened, `fix` what
/// to do.
pub fn Answer::refuse(code : Refusal, message : String, fix : String) -> Answer {
  Refused(error=message, faults=[{ code, message, fix, }])
}

///|
/// The exit code: derived here, from the first fault's refusal.
pub fn Answer::exit_code(
  self : Answer,
) -> ExitCode where {
  proof_ensure: result => 0 <= result.code && result.code <= 125,
} {
  match self {
    Refused(faults~, ..) =>
      if faults.length() > 0 {
        faults[0].code.exit_code()
      } else {
        ExitCode::new(1)
      }
    _ => ExitCode::new(0)
  }
}

///|
#derive(Eq, Debug, FromJson, ToJson)
pub(all) struct Trace {
  name : String
  visited : FixedArray[String]
}
