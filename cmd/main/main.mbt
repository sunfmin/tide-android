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
  Live
  Record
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
          #|Create an editable Android project in a new directory. Start with the Walk navigation demo or use --template todo for an interactive Compose task list with isolated test fixtures. Returns the project path and starter counts. Existing directories are refused.
          #|
          #|Edit assets/app.json (name, start and scenes by ID). Each scene has a kicker, title, body and actions. Give each action an id, label and to (target scene ID). Use simple ASCII IDs. Edit scenarios.json to describe paths from start, each with a name and steps of tap (action ID) and expect (scene ID). Edit native layout in src/MainActivity.java or src/MainActivity.kt.
          #|
          #|The Todo starter includes task input, editing, completion, filtering, deletion and recovery. Edit assets/app.json to change its sample data. User tasks live separately on the device. Use a different application ID for each app you want installed alongside another.
        ),
        args=[
          directory(),
          @help.Arg::option(
            "template",
            field=Text,
            help="Starter project.",
            default="walk",
            values=[
              ("walk", "Route selection demo"),
              ("todo", "Editable task list for Compose"),
            ],
          ),
          @help.Arg::option(
            "ui",
            field=Text,
            help="Native toolkit. Auto selects Views for walk and Compose for todo.",
            default="auto",
            values=[
              ("auto", "Use the template default"),
              ("views", "Java and Android Views"),
              ("compose", "Kotlin and Jetpack Compose"),
            ],
          ),
          @help.Arg::option(
            "id",
            field=Text,
            help="Android app ID. Defaults to local.tide.walk, local.tide.compose or local.tide.todo.",
            default="",
          ),
        ],
      )
    Check =>
      project_command(
        "check", "Validate the scene graph, labels, destinations, reachable scenes and scenario shape. Returns project path and counts. Use replay to assert the transitions.",
      )
    Replay =>
      project_command(
        "replay", "Run each scenario from a fresh initial state against assets/app.json. Checks transitions and Todo state assertions. Returns visited paths or the first failing step. No device or UI rendering.",
      )
    Preview =>
      project_command(
        "preview", "Replace the single Tide preview in Omalauncher's app drawer with a snapshot of the validated graph. Returns the .owl path and owl-check output. Uses the built-in view, independent of changes to Java or Kotlin. Re-run after edits.",
      )
    Build =>
      project_command(
        "build", "Replay first, then compile and verify a debug-signed APK in build/app-debug.apk. Requires Bash, JDK 17 and Android SDK (ANDROID_HOME, platform 34 and build-tools 34.0.0), or an ARM tools bundle (TIDE_ANDROID_TOOLS) for Views. Compose runs the project's Gradle scripts and requires Gradle 8.7 plus the SDK. Use trusted projects only. Does not install or publish. Returns APK path and replay results.",
      )
    Device =>
      @help.CommandHelp::new(
        "device",
        group=by_the_agent,
        text=(
          #|Replay, build, install and test this project on one authorized Android device. Replaces the app and its test-only instrumentation APK with adb install -r. The app's task restarts for each scenario. Use a dedicated test package and keep the screen unlocked. No data clearing or interaction outside the app.
          #|
          #|Checks the rendered text and controls after each action and captures the app window, including each starting scene. Todo runs use isolated fixtures and check input text, item order and checked state. Returns report (JSON), gallery (standalone HTML) and frames. Each run writes a fresh build/device/run.* directory. A failure exits nonzero and keeps available evidence.
          #|
          #|Requires the build tools, adb, jq, base64 and timeout. If more than one device is connected, specify --serial or ANDROID_SERIAL. Compose supports --variant to exercise app-local colors and font scaling. To compare against a reviewed run, pass --baseline with its directory relative to the project or absolute. Comparison requires matching variants, paths, sizes and pixels for all frames.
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
          @help.Arg::option(
            "orientation",
            field=Text,
            default="system",
            help="Request an orientation only for visible test activities. The runner verifies the window dimensions.",
            values=[
              ("system", "Use the device orientation"),
              ("portrait", "Test a taller window"),
              ("landscape", "Test a wider window"),
            ],
          ),
          @help.Arg::option(
            "variant",
            field=Text,
            default="system",
            help="Display settings for this run only. Overrides require the Compose template.",
            values=[
              ("system", "Follow the phone's display settings"),
              ("light", "Use the light color scheme"),
              ("dark", "Use the dark color scheme"),
              ("large", "Use 150% text with the system color scheme"),
              (
                "all", "Install once and compare light, dark and 150% text side by side",
              ),
            ],
          ),
        ],
      )
    Live =>
      @help.CommandHelp::new(
        "live",
        group=by_the_agent,
        text=(
          #|Serve a Compose debug project on 127.0.0.1 for local Moonlight clients. Run device first on an authorized, unlocked Android phone. This checks both installed APKs, starts the fixture runner and publishes a temporary provider registration. Keep the phone unlocked and the app visible.
          #|
          #|Prints a JSON line with serving (URL) and provider. The URL opens an interactive viewer. Close stdin or press Ctrl+C to stop. The final line gives stopped and requests. Each session uses test fixtures. Use invented titles and only run on a trusted computer. Other local processes can open a test session while the command runs.
        ),
        args=[
          directory(),
          @help.Arg::option(
            "serial",
            field=Text,
            default="",
            help="ADB serial, ANDROID_SERIAL or the only authorized device.",
          ),
          @help.Arg::option(
            "port",
            field=Whole,
            default="0",
            help="Port on 127.0.0.1, or 0 for a free port.",
          ),
        ],
      )
    Record =>
      @help.CommandHelp::new(
        "record",
        group=by_the_agent,
        text=(
          #|Record a flow in an installed Todo debug app. Start a private fixture session and perform actions on the phone. Tap 完成 to save the recorded actions and entered task titles on the device. Recordings exclude personal list data, keystroke history, coordinates and screenshots.
          #|
          #|Run record DIR --mode list to see saved recording IDs. Use --mode import [--take ID] [--name NAME] to validate and append one scenario to scenarios.json. This checks the full offline replay before writing. Existing scenarios and the recording on the phone are kept. Returns mode, applicationId, recordings, scenario and steps.
        ),
        args=[
          directory(),
          @help.Arg::option(
            "mode",
            field=Text,
            default="start",
            help="Operation to perform.",
            values=[
              ("start", "Open an isolated recording session"),
              ("list", "List saved recording IDs"),
              ("import", "Append a validated scenario"),
            ],
          ),
          @help.Arg::option(
            "fixture",
            field=Text,
            default="sample",
            help="Initial task list for start.",
            values=[
              ("sample", "Sample tasks"),
              ("empty", "Empty list"),
              ("loadError", "First load fails"),
            ],
          ),
          @help.Arg::option(
            "take",
            field=Text,
            default="",
            help="Recording ID for import. Defaults to the newest recording.",
          ),
          @help.Arg::option(
            "name",
            field=Text,
            default="",
            help="New scenario name for import. Defaults to the recording ID.",
          ),
          @help.Arg::option(
            "serial",
            field=Text,
            default="",
            help="ADB device serial. Defaults to ANDROID_SERIAL or the only connected device.",
          ),
        ],
      )
    Doctor =>
      @help.CommandHelp::new(
        "doctor",
        group=by_the_agent,
        text=(
          #|Check for the selected Android build tools. This checks local files and commands. Project generation, checking and replay work without an SDK.
          #|
          #|Answers `{"findings": [{"finding": "…", "fix": "…"}]}`, empty when there is nothing to fix.
        ),
        args=[ui_option()],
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
      #|Create small, interactive Android prototypes with a shared scene graph for local replay, launcher preview, Android Views and Jetpack Compose.
      #|
      #|Commands answer one JSON object on stdout. The live server also announces its address on startup. A refusal is `{"error": "…", "faults": [{"code": "…", "message": "…", "fix": "…"}]}`, its exit code the first fault's; each code is one of:
      #|
      #|{table:refusal}
      #|
      #|Run `doctor`, then `new Walk`, `check Walk`, `replay Walk` and `build Walk`. Use `device Walk` for an end-to-end test on an authorized Android device. On Omalauncher, `preview Walk` also gives you a tappable draft without installing the APK.
    ),
    commands=[
      Doctor,
      New,
      Check,
      Replay,
      Preview,
      Build,
      Device,
      Record,
      Live,
      Help,
    ],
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
fn ui_option() -> @help.Arg {
  @help.Arg::option(
    "ui",
    field=Text,
    help="Native Android UI toolkit.",
    default="views",
    values=[
      ("views", "Java and Android Views"),
      ("compose", "Kotlin and Jetpack Compose"),
    ],
  )
}

///|
fn project_command(name : String, text : String) -> @help.CommandHelp {
  @help.CommandHelp::new(name, group=by_the_agent, text~, args=[directory()])
}
