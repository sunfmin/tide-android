///|
/// Who runs a command: the agent.
let by_the_agent : String = "Run by the agent"

///|
/// The binary's commands, each answering its help.
enum Command {
  New
  Check
  Replay
  Preview
  Build
  Device
  Doctor
  Help
}

///|
impl @help.Command for Command with fn help(self) {
  match self {
    New =>
      @help.CommandHelp::new(
        "new",
        group=by_the_agent,
        text=(
          #|Create an editable Java/Android Views project in a new directory. Returns its path and starter scene counts. Existing directories are refused.
          #|
          #|Edit assets/app.json (name, start and scenes by ID). Each scene has a kicker, title, body and actions. Give each action an id, label and to (target scene ID). Use simple ASCII IDs. Edit scenarios.json to describe paths from start, each with a name and steps of tap (action ID) and expect (scene ID). Keep the native view in src/MainActivity.java.
          #|
          #|Use a different application ID for each app you want installed alongside another.
        ),
        args=[
          directory(),
          @help.Arg::option(
            "id",
            field=Text,
            help="Android application ID, lowercase segments separated by dots.",
            default="local.tide.walk",
          ),
        ],
      )
    Check =>
      project_command(
        "check", "Validate the scene graph, labels, destinations, reachable scenes and scenario shape. Returns project path and counts. Use replay to assert the transitions.",
      )
    Replay =>
      project_command(
        "replay", "Run all scenarios from the initial scene against assets/app.json. Returns each visited path or the first failing step. No device, UI rendering or taps on the phone.",
      )
    Preview =>
      project_command(
        "preview", "Replace the single Tide preview in Omalauncher's app drawer with a snapshot of the validated graph. Returns the .owl path and owl-check output. Uses the built-in view, independent of changes to Java. Re-run after edits.",
      )
    Build =>
      project_command(
        "build", "Replay first, then compile and verify a debug-signed APK in build/app-debug.apk. Requires Bash, JDK 17 and Android SDK (ANDROID_HOME, platform 34 and build-tools 34.0.0, or point TIDE_ANDROID_BUILD_TOOLS to a build-tools directory), or an ARM tools bundle (TIDE_ANDROID_TOOLS). Does not install or publish. Returns APK path and replay results.",
      )
    Device =>
      @help.CommandHelp::new(
        "device",
        group=by_the_agent,
        text=(
          #|Replay, build, install and test this project on one authorized Android device. Replaces the app and its test-only instrumentation APK with adb install -r. The app's task restarts for each scenario. Use a dedicated test package and keep the screen unlocked. No data clearing or interaction outside the app.
          #|
          #|Checks the displayed labels and enabled buttons after each touch and captures the app window, including each starting scene. Returns report (JSON), gallery (standalone HTML) and frames. Each run writes a fresh build/device/run.* directory. A failure exits nonzero and keeps available evidence.
          #|
          #|Requires the build tools, adb, jq, base64 and timeout. If more than one device is connected, specify --serial or ANDROID_SERIAL. To compare against a reviewed run, pass --baseline with its directory relative to the project or absolute. Comparison requires matching paths, sizes and pixels for all frames.
        ),
        args=[
          directory(),
          @help.Arg::option(
            "serial",
            field=Text,
            default="",
            help="ADB device serial. Defaults to ANDROID_SERIAL or the only connected device.",
          ),
          @help.Arg::option(
            "baseline",
            field=Text,
            default="",
            help="Directory of a successful reference run to compare pixel for pixel.",
          ),
        ],
      )
    Doctor =>
      @help.CommandHelp::new(
        "doctor",
        group=by_the_agent,
        text=(
          #|Check for the Android build tools. Project generation, checking and replay work without an SDK.
          #|
          #|Answers `{"findings": [{"finding": "…", "fix": "…"}]}`, empty when there is nothing to fix.
        ),
      )
    Help =>
      @help.CommandHelp::new(
        "help",
        group=by_the_agent,
        text="Shows one topic of this manual, or all of it.",
        args=[
          @help.Arg::positional(
            "topic",
            help="The topic, or `all` for the whole manual; none answers the index.",
            required=false,
          ),
        ],
        request=false,
      )
  }
}

///|
/// The binary's manual, assembled from the help written on each type.
fn manual() -> @help.Help[Command] {
  @help.Help::new(
    @core.binary,
    text=(
      #|Create small, interactive Android prototypes with a shared scene graph for local replay, launcher preview and native Android Views.
      #|
      #|Every command answers one JSON object on stdout. A refusal is `{"error": "…", "faults": [{"code": "…", "message": "…", "fix": "…"}]}`, its exit code the first fault's; each code is one of:
      #|
      #|{table:refusal}
      #|
      #|Run `doctor`, then `new Walk`, `check Walk`, `replay Walk` and `build Walk`. Use `device Walk` for an end-to-end test on an authorized Android device. On Omalauncher, `preview Walk` also gives you a tappable draft without installing the APK.
    ),
    commands=[Doctor, New, Check, Replay, Preview, Build, Device, Help],
  ).table("refusal", @core.Refusal::all())
}

///|
/// Prints `answer` and exits with its code.
fn finish(answer : @core.Answer) -> Unit {
  @output.answer(ToJson::to_json(answer))
  exit(answer)
}

///|
/// Exits with `answer`'s code, once it is printed.
fn exit(answer : @core.Answer) -> Unit {
  let code = answer.exit_code().get()
  if code != 0 {
    @env.exit(code)
  }
}

///|
/// Answers `help`: the index with no topic, else the topic, `all` the whole
/// manual.
fn help(manual : @help.Help[Command], args : @argparse.Matches) -> Unit {
  let topic = value(args, "topic")
  let answer = try {
    if topic == "" {
      manual.index()
    } else {
      manual.topic_help(topic)
    }
  } catch {
    Faults(faults) => return finish(@core.Answer::usage(faults.join("; ")))
  }
  @output.markdown(answer)
}

///|
/// Entry point: parse argv into a `Request`, carry it to `handle`, print its
/// `Answer` with the exit code it derives.
async fn main {
  let argv = @env.args()[1:].to_owned()
  if argv == ["--version"] {
    @output.markdown("\{@core.binary} \{version}")
    return
  }
  let manual = manual()
  match manual.parse(argv, env=@env.get_env_vars()) {
    Answer(text) => @output.markdown(text)
    Refused(why) =>
      finish(@core.Answer::usage(why, command?=manual.command_named(argv)))
    Run(Help, args) => help(manual, args)
    // Every other command: its `Request`, read as its help declares it.
    Run(command, args) => {
      guard request(manual, command, args) is Some(request) else { return }
      finish(@service.handle(request))
    }
  }
}

///|
/// `command`'s `Request`, read from `args` as its help declares each
/// field; `None` once the refusal of what it lacks is printed.
fn request(
  manual : @help.Help[Command],
  command : Command,
  args : @argparse.Matches,
) -> @core.Request? {
  let refused = match manual.request(command, args) {
    Ok(json) =>
      try {
        return Some(@json.from_json(json))
      } catch {
        error => error.to_string()
      }
    Err(why) => why
  }
  finish(@core.Answer::usage(refused))
  None
}

///|
/// The one value an argument was given; empty when it was given none.
fn value(args : @argparse.Matches, name : String) -> String {
  match args.values.get(name) {
    Some([value, ..]) => value
    _ => ""
  }
}

///|
fn directory() -> @help.Arg {
  @help.Arg::positional("dir", field=Text, help="Project directory, e.g. Walk.")
}

///|
fn project_command(name : String, text : String) -> @help.CommandHelp {
  @help.CommandHelp::new(name, group=by_the_agent, text~, args=[directory()])
}
