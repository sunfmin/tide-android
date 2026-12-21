///|
async fn record(
  dir : String,
  request : @core.Request,
  data : Json,
  cases : Json,
) -> @core.Answer {
  guard request is Record(mode~, fixture~, take~, name~, serial~, ..) else {
    return @core.Answer::usage("Expected a recording command")
  }
  if mode != "import" && (!name.is_empty() || !take.is_empty()) {
    return @core.Answer::usage(
      "--name and --take require --mode import",
      command="record",
    )
  }
  if mode != "start" && fixture != "sample" {
    return @core.Answer::usage(
      "--fixture is for starting a recording",
      command="record",
    )
  }
  if !name.is_empty() && name.trim().is_empty() {
    return @core.Answer::usage(
      "The scenario name cannot be blank",
      command="record",
    )
  }
  let result = @process.run(
    "bash",
    [
      "-c",
      device_script + "\n" + record_script + "\n" + android_script,
      "tide-android",
      "record",
      serial,
      mode,
      fixture,
      take,
    ],
    cwd=dir,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  let fix = "Check the installed Todo debug app, the selected device and saved recordings"
  if result.exit_code != 0 {
    return @core.Answer::refuse(
      Host,
      result.stderr_text().trim().to_owned(),
      fix,
    )
  }
  let raw = @json.parse(result.stdout_text(), reject_duplicate_keys=true)
  guard raw is Object(obj) &&
    obj.get("applicationId") is Some(String(app_id)) &&
    @graph.valid_package(app_id) &&
    obj.get("recordings") is Some(ids) else {
    return @core.Answer::refuse(Host, "Invalid recording response", fix)
  }
  let recordings : FixedArray[String] = @json.from_json(ids)
  if mode != "import" {
    return Recorded(mode~, app_id~, recordings~, scenario="", steps=0)
  }
  guard recordings.length() == 1 && obj.get("payload") is Some(String(payload)) else {
    return @core.Answer::refuse(Invalid, "Missing recording", fix)
  }
  let file = @json.parse(payload, reject_duplicate_keys=true) catch {
    err => return @core.Answer::refuse(Invalid, err.to_string(), fix)
  }
  guard file is Object(body) &&
    body.get("version") == Some(Json::number(1)) &&
    body.get("kind") is Some(String("todo")) &&
    body.get("fixture") is Some(String(initial)) &&
    body.get("steps") is Some(Array(steps)) &&
    !steps.is_empty() &&
    steps.length() <= 100 else {
    return @core.Answer::refuse(
      Invalid,
      "Expected a version 1 Todo recording with 1 to 100 steps",
      fix,
    )
  }
  let scenario = if name.is_empty() {
    recordings[0]
  } else {
    name.trim().to_owned()
  }
  let addition : Json = {
    "name": @json.to_json(scenario),
    "fixture": @json.to_json(initial),
    "steps": @json.to_json(steps),
  }
  let path = dir + "/scenarios.json"
  if append_recording(path, data, cases, addition) is Some(problem) {
    return @core.Answer::refuse(
      Invalid,
      problem,
      "Check the recording, fixture and scenario names in " + path,
    )
  }
  Recorded(mode~, app_id~, recordings~, scenario~, steps=steps.length())
}

///|
/// Validate the complete proposed file and avoid reformatting existing scenarios.
async fn append_recording(
  path : String,
  data : Json,
  cases : Json,
  addition : Json,
) -> String? {
  let changed = "Scenario file changed during import"
  guard @fs.kind(path, follow_symlink=false) is Regular else {
    return Some("Expected a regular scenario file")
  }
  let original = @fs.read_text(path)
  guard @json.parse(original, reject_duplicate_keys=true) == cases &&
    original.trim_end().strip_suffix("]") is Some(before) else {
    return Some(changed)
  }
  let appended = before.trim_end().to_owned() +
    ",\n  " +
    addition.stringify() +
    "\n]\n"
  let candidate = @graph.TodoProject::read(
    data,
    @json.parse(appended, reject_duplicate_keys=true),
  ) catch {
    err => return Some(err.to_string())
  }
  if candidate.replay() is Err(message) {
    return Some(message)
  }
  let tmp = path + ".tide-import"
  @fs.write_text(tmp, appended, create_mode=CreateNew)
  defer @fs.remove(tmp, allow_missing=true)
  if @fs.read_text(path) != original ||
    !(@fs.kind(path, follow_symlink=false) is Regular) {
    return Some(changed)
  }
  @fs.rename(tmp, path, replace=true)
  None
}
