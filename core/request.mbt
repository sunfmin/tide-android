// Generated from the manual by `TIDE_ANDROID_REQUEST=write moon test --target native -p tide-android/cmd/main`: never edit it by hand.

///|
/// A command, as data: what the binary parsed, one variant per command of
/// the manual, each field declared by an argument of the command.
#derive(Eq, Debug)
pub(all) enum Request {
  /// `doctor`, as `--help` says.
  Doctor(ui~ : String)
  /// `new`, as `--help` says.
  New(dir~ : String, template~ : String, ui~ : String, id~ : String)
  /// `check`, as `--help` says.
  Check(dir~ : String)
  /// `replay`, as `--help` says.
  Replay(dir~ : String)
  /// `preview`, as `--help` says.
  Preview(dir~ : String)
  /// `build`, as `--help` says.
  Build(dir~ : String)
  /// `device`, as `--help` says.
  Device(dir~ : String, serial~ : String, baseline~ : String, orientation~ : String, variant~ : String)
  /// `record`, as `--help` says.
  Record(dir~ : String, mode~ : String, fixture~ : String, take~ : String, name~ : String, serial~ : String)
  /// `live`, as `--help` says.
  Live(dir~ : String, serial~ : String, port~ : Int32)
}

///|
/// The request as JSON: its command under `command`, its verb under `verb`,
/// its fields beside them, an optional field `null` when `None`.
pub impl ToJson for Request with fn to_json(self) {
  match self {
    Doctor(ui~) => @help.tagged("doctor", [("ui", ToJson::to_json(ui))])
    New(dir~, template~, ui~, id~) =>
      @help.tagged("new", [("dir", ToJson::to_json(dir)), ("template", ToJson::to_json(template)), ("ui", ToJson::to_json(ui)), ("id", ToJson::to_json(id))])
    Check(dir~) => @help.tagged("check", [("dir", ToJson::to_json(dir))])
    Replay(dir~) => @help.tagged("replay", [("dir", ToJson::to_json(dir))])
    Preview(dir~) => @help.tagged("preview", [("dir", ToJson::to_json(dir))])
    Build(dir~) => @help.tagged("build", [("dir", ToJson::to_json(dir))])
    Device(dir~, serial~, baseline~, orientation~, variant~) =>
      @help.tagged("device", [("dir", ToJson::to_json(dir)), ("serial", ToJson::to_json(serial)), ("baseline", ToJson::to_json(baseline)), ("orientation", ToJson::to_json(orientation)), ("variant", ToJson::to_json(variant))])
    Record(dir~, mode~, fixture~, take~, name~, serial~) =>
      @help.tagged("record", [("dir", ToJson::to_json(dir)), ("mode", ToJson::to_json(mode)), ("fixture", ToJson::to_json(fixture)), ("take", ToJson::to_json(take)), ("name", ToJson::to_json(name)), ("serial", ToJson::to_json(serial))])
    Live(dir~, serial~, port~) =>
      @help.tagged("live", [("dir", ToJson::to_json(dir)), ("serial", ToJson::to_json(serial)), ("port", ToJson::to_json(port))])
  }
}

///|
/// The request `json` holds, every key known: what [ToJson] writes, an
/// optional field or a flag also left out.
pub impl @json.FromJson for Request with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  let request : Request = match (fields.command(), fields.verb()) {
    ("doctor", None) => Doctor(ui=fields.or("ui", "views"))
    ("new", None) =>
      New(dir=fields.need("dir"), template=fields.or("template", "walk"), ui=fields.or("ui", "auto"), id=fields.or("id", ""))
    ("check", None) => Check(dir=fields.need("dir"))
    ("replay", None) => Replay(dir=fields.need("dir"))
    ("preview", None) => Preview(dir=fields.need("dir"))
    ("build", None) => Build(dir=fields.need("dir"))
    ("device", None) =>
      Device(dir=fields.need("dir"), serial=fields.or("serial", ""), baseline=fields.or("baseline", ""), orientation=fields.or("orientation", "system"), variant=fields.or("variant", "system"))
    ("record", None) =>
      Record(dir=fields.need("dir"), mode=fields.or("mode", "start"), fixture=fields.or("fixture", "sample"), take=fields.or("take", ""), name=fields.or("name", ""), serial=fields.or("serial", ""))
    ("live", None) =>
      Live(dir=fields.need("dir"), serial=fields.or("serial", ""), port=fields.or("port", 0))
    (command, verb) => raise fields.unknown(command, verb)
  }
  fields.end()
  request
}
