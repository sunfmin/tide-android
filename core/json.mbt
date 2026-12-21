///|
pub impl ToJson for Finding with fn to_json(self) {
  { "finding": ToJson::to_json(self.finding), "fix": ToJson::to_json(self.fix) }
}

///|
pub impl @json.FromJson for Finding with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("finding") is Some(String(finding)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a finding is `{\"finding\", \"fix\"}`")
  }
  { finding, fix, }
}

///|
pub impl ToJson for Refusal with fn to_json(self) {
  Json::string(@help.Table::code(self))
}

///|
pub impl @json.FromJson for Refusal with fn from_json(json, path) {
  guard json is String(code) else { raise path.error("a code is a string") }
  match
    Refusal::all().search_by(refusal => @help.Table::code(refusal) == code) {
    Some(i) => Refusal::all()[i]
    None => raise path.error("no refusal `\{code}`")
  }
}

///|
pub impl ToJson for Fault with fn to_json(self) {
  {
    "code": ToJson::to_json(self.code),
    "message": ToJson::to_json(self.message),
    "fix": ToJson::to_json(self.fix),
  }
}

///|
pub impl @json.FromJson for Fault with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("code") is Some(code) &&
    object.get("message") is Some(String(message)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a fault is `{\"code\", \"message\", \"fix\"}`")
  }
  { code: @json.from_json(code, path~), message, fix, }
}

///|
/// An answer prints its fields alone, with no tag naming it.
pub impl ToJson for Answer with fn to_json(self) {
  match self {
    Doctor(findings~) => { "findings": ToJson::to_json(findings) }
    Project(dir~, scenes~, scenarios~) =>
      {
        "dir": ToJson::to_json(dir),
        "scenes": ToJson::to_json(scenes),
        "scenarios": ToJson::to_json(scenarios),
      }
    Replayed(paths~) => { "paths": ToJson::to_json(paths) }
    Built(apk~, paths~) =>
      { "apk": ToJson::to_json(apk), "paths": ToJson::to_json(paths) }
    Tested(report~, gallery~, frames~) =>
      {
        "report": ToJson::to_json(report),
        "gallery": ToJson::to_json(gallery),
        "frames": ToJson::to_json(frames),
      }
    Stopped(stopped~, requests~) =>
      {
        "stopped": ToJson::to_json(stopped),
        "requests": ToJson::to_json(requests),
      }
    Recorded(mode~, app_id~, recordings~, scenario~, steps~) =>
      {
        "mode": ToJson::to_json(mode),
        "applicationId": ToJson::to_json(app_id),
        "recordings": ToJson::to_json(recordings),
        "scenario": ToJson::to_json(scenario),
        "steps": ToJson::to_json(steps),
      }
    Previewed(owl~, report~) =>
      { "owl": ToJson::to_json(owl), "report": ToJson::to_json(report) }
    Refused(error~, faults~) =>
      { "error": ToJson::to_json(error), "faults": ToJson::to_json(faults) }
  }
}

///|
/// Reads the first variant whose fields fit.
pub impl @json.FromJson for Answer with fn from_json(json, path) {
  guard json is Object(object) else {
    raise path.error("an answer is an object")
  }
  if object.get("findings") is Some(findings) {
    Doctor(findings=@json.from_json(findings, path~))
  } else if object.get("paths") is Some(v) {
    let paths : FixedArray[Trace] = @json.from_json(v, path~)
    if object.get("apk") is Some(String(apk)) {
      Built(apk~, paths~)
    } else {
      Replayed(paths~)
    }
  } else if object.get("dir") is Some(String(dir)) &&
    object.get("scenes") is Some(s) &&
    object.get("scenarios") is Some(t) {
    Project(
      dir~,
      scenes=@json.from_json(s, path~),
      scenarios=@json.from_json(t, path~),
    )
  } else if object.get("gallery") is Some(String(gallery)) &&
    object.get("report") is Some(String(report)) &&
    object.get("frames") is Some(frames) {
    Tested(report~, gallery~, frames=@json.from_json(frames, path~))
  } else if object.get("stopped") is Some(String(stopped)) &&
    object.get("requests") is Some(count) {
    Stopped(stopped~, requests=@json.from_json(count, path~))
  } else if object.get("mode") is Some(String(mode)) &&
    object.get("applicationId") is Some(String(app_id)) &&
    object.get("recordings") is Some(takes) &&
    object.get("scenario") is Some(String(scenario)) &&
    object.get("steps") is Some(steps) {
    Recorded(
      mode~,
      app_id~,
      recordings=@json.from_json(takes, path~),
      scenario~,
      steps=@json.from_json(steps, path~),
    )
  } else if object.get("owl") is Some(String(owl)) &&
    object.get("report") is Some(String(report)) {
    Previewed(owl~, report~)
  } else if object.get("error") is Some(String(error)) &&
    object.get("faults") is Some(faults) {
    Refused(error~, faults=@json.from_json(faults, path~))
  } else {
    raise path.error("no answer has these fields")
  }
}

///|
/// An optional field read back from `@help.nullable`: its value, or `None`
/// for `null` or no field at all. `json` is the object's field, as `get`
/// answers it.
pub fn[T : @json.FromJson] optional_from(
  json : Json?,
  path : @json.JsonPath,
) -> T? raise @json.JsonDecodeError {
  match json {
    None | Some(Null) => None
    Some(json) => Some(@json.from_json(json, path~))
  }
}
