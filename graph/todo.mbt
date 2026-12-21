///|
/// An executable reference model for the editable list. Every replay uses a
/// private copy of the fixture. Only the expected state crosses into Android.
#derive(FromJson, ToJson)
priv struct Item {
  id : Int32
  title : String
  done : Bool
}

///|
#derive(FromJson)
priv struct TodoScene {
  title : String
}

///|
#derive(FromJson)
priv struct TodoApp {
  kind : String
  name : String
  start : String
  scenes : Map[String, TodoScene]
  items : Array[Item]
}

///|
#derive(FromJson)
priv struct TodoCheck {
  count : Int32?
  id : Int32?
  title : String?
  done : Bool?
  absent : Int32?
  visible : Array[Int32]?
  draft : String?
  saveEnabled : Bool?
}

///|
#derive(FromJson)
priv struct TodoStep {
  tap : String?
  input : String?
  text : String?
  expect : String
  check : TodoCheck?
}

///|
#derive(FromJson)
priv struct TodoCase {
  name : String
  fixture : String?
  steps : Array[TodoStep]
}

///|
pub struct TodoProject {
  priv app : TodoApp
  priv scenarios : Array[TodoCase]
}

///|
fn reject_extra(
  obj : Json,
  allowed : Array[String],
  context : String,
) -> Unit raise {
  if obj is Object(props) {
    for key, _ in props {
      if !allowed.contains(key) {
        raise Failure(context + ": unknown field " + key)
      }
    }
  }
}

///|
pub fn TodoProject::read(data : Json, cases : Json) -> TodoProject raise {
  let app : TodoApp = @json.from_json(data)
  let scenarios : Array[TodoCase] = @json.from_json(cases)
  if app.kind != "todo" || app.start != "list" || app.name.trim().is_empty() {
    raise Failure("Expected a named todo project starting at list")
  }
  let required = ["list", "create", "edit", "confirm", "error"]
  for id in required {
    guard app.scenes.get(id) is Some(s) && !s.title.trim().is_empty() else {
      raise Failure("Missing scene title: " + id)
    }
  }
  if app.scenes.length() != required.length() {
    raise Failure("Unexpected Todo scene")
  }
  let ids = Set([])
  for item in app.items {
    if item.id <= 0 || item.id >= 2147483647 || ids.contains(item.id) {
      raise Failure("Invalid or duplicate item ID: " + item.id.to_string())
    }
    if item.title.trim().is_empty() ||
      item.title.trim().to_owned() != item.title ||
      !valid_text(item.title) {
      raise Failure("Invalid task title for " + item.id.to_string())
    }
    ids.insert(item.id)
  }
  if scenarios.is_empty() {
    raise Failure("no scenarios")
  }
  let names = Set([])
  for test_case in scenarios {
    if test_case.name.trim().is_empty() ||
      names.contains(test_case.name) ||
      test_case.steps.is_empty() {
      raise Failure(
        "Empty or duplicate scenario or no steps: " + test_case.name,
      )
    }
    names.insert(test_case.name)
    guard test_case.fixture is (None | Some("sample" | "empty" | "loadError")) else {
      raise Failure(test_case.name + ": unknown fixture")
    }
    for i, step in test_case.steps {
      let context = "\{test_case.name} step \{i + 1}"
      if !app.scenes.contains(step.expect) {
        raise Failure(context + ": unknown scene " + step.expect)
      }
      match (step.tap, step.input, step.text) {
        (Some(tap), None, None) if identifier(tap) => ()
        (None, Some("title"), Some(text)) if valid_text(text) => ()
        _ =>
          raise Failure(
            context +
            ": specify a tap or a title input of at most 120 UTF-16 units",
          )
      }
      if step.check is Some(check) {
        if check.id is None && (check.title is Some(_) || check.done is Some(_)) {
          raise Failure(context + ": title and done assertions require an id")
        }
      }
    }
  }
  // Unknown assertions must never silently pass as empty checks.
  if cases is Array(all) {
    for spec in all {
      reject_extra(spec, ["name", "fixture", "steps"], "scenario")
      if spec is Object(obj) && obj.get("steps") is Some(Array(steps)) {
        for step in steps {
          reject_extra(
            step,
            ["tap", "input", "text", "expect", "check"],
            "step",
          )
          if step is Object(fields) && fields.get("check") is Some(check) {
            reject_extra(
              check,
              [
                "count", "id", "title", "done", "absent", "visible", "draft", "saveEnabled",
              ],
              "check",
            )
            if check is Object(assertions) &&
              (assertions.is_empty() || assertions.values().any(v => v is Null)) {
              raise Failure("Empty or null Todo assertion")
            }
          }
        }
      }
    }
  }
  { app, scenarios, }
}

///|
fn valid_text(text : String) -> Bool {
  text.length() <= 120 &&
  !text.contains("\n") &&
  !text.contains("\r") &&
  !text.contains("\u0000")
}

///|
pub fn TodoProject::counts(self : TodoProject) -> (Int32, Int32) {
  (self.app.scenes.length(), self.scenarios.length())
}

///|
priv struct ListState {
  mut scene : String
  items : Array[Item]
  mut next : Int32
  mut filter : String
  mut selected : Int32
  mut draft : String
}

///|
fn ListState::visible(self : ListState) -> Array[Item] {
  self.items.filter(item => {
    self.filter == "all" || item.done == (self.filter == "done")
  })
}

///|
fn ListState::enabled(self : ListState) -> Bool {
  self.scene is ("create" | "edit") && !self.draft.trim().is_empty()
}

///|
fn ListState::snapshot(self : ListState) -> Json {
  {
    "items": @json.to_json(self.visible()),
    "count": @json.to_json(self.items.length()),
    "completed": @json.to_json(self.items.filter(x => x.done).length()),
    "filter": @json.to_json(self.filter),
    "selected": @json.to_json(self.selected),
    "draft": @json.to_json(self.draft),
    "saveEnabled": @json.to_json(self.enabled()),
  }
}

///|
fn ListState::close(self : ListState) -> Unit {
  self.draft = ""
  self.selected = 0
  self.scene = "list"
}

///|
fn ListState::apply_step(self : ListState, step : TodoStep) -> String? {
  if step.text is Some(text) {
    guard self.scene is ("create" | "edit") else {
      return Some("title input unavailable")
    }
    self.draft = text
    return None
  }
  let tap = step.tap.unwrap_or("")
  match (self.scene, tap) {
    ("error", "retry") => self.close()
    ("list", "add") => self.scene = "create"
    ("list", "open" | "done" | "all") => self.filter = tap
    ("list", _) => {
      guard self.items.search_by(item => {
          let id = item.id.to_string()
          (tap == "toggle-" + id || tap == "edit-" + id) &&
          (self.filter == "all" || item.done == (self.filter == "done"))
        })
        is Some(i) else {
        return Some("unavailable")
      }
      let item = self.items[i]
      if tap.has_prefix("toggle-") {
        self.items[i] = { ..item, done: !item.done, }
      } else {
        self.scene = "edit"
        self.selected = item.id
        self.draft = item.title
      }
    }
    ("create" | "edit", "cancel") => self.close()
    ("create" | "edit", "save") => {
      guard self.enabled() else { return Some("save disabled") }
      let title = self.draft.trim().to_owned()
      if self.scene == "create" {
        if self.next >= 2147483647 {
          return Some("item ID limit")
        }
        self.items.insert(0, { id: self.next, title, done: false, })
        self.next += 1
        self.filter = "all"
      } else {
        guard self.items.search_by(item => item.id == self.selected) is Some(i) else {
          return Some("item missing")
        }
        self.items[i] = { ..self.items[i], title, }
      }
      self.close()
    }
    ("edit", "delete") => self.scene = "confirm"
    ("confirm", "keep") => self.scene = "edit"
    ("confirm", "remove") => {
      guard self.items.search_by(item => item.id == self.selected) is Some(i) else {
        return Some("item missing")
      }
      ignore(self.items.remove(i))
      self.close()
    }
    _ => return Some("unavailable")
  }
  None
}

///|
fn ListState::assert_step(self : ListState, step : TodoStep) -> String? {
  if self.scene != step.expect {
    return Some("expected \{step.expect}, got \{self.scene}")
  }
  guard step.check is Some(rule) else { return None }
  if rule.count is Some(n) && self.items.length() != n {
    return Some("expected count \{n}, got \{self.items.length()}")
  }
  if rule.visible is Some(ids) && self.visible().map(item => item.id) != ids {
    return Some("visible item order differs")
  }
  if rule.absent is Some(id) && self.items.any(item => item.id == id) {
    return Some("expected item \{id} to be absent")
  }
  if rule.draft is Some(text) && text != self.draft {
    return Some("draft text differs")
  }
  if rule.saveEnabled is Some(value) && value != self.enabled() {
    return Some("saveEnabled differs")
  }
  if rule.id is Some(id) {
    guard self.items.search_by(item => item.id == id) is Some(i) else {
      return Some("missing item \{id}")
    }
    if rule.title is Some(text) && text != self.items[i].title {
      return Some("item \{id} title differs")
    }
    if rule.done is Some(value) && value != self.items[i].done {
      return Some("item \{id} done differs")
    }
  }
  None
}

///|
pub fn TodoProject::replay(
  self : TodoProject,
) -> Result[(FixedArray[@core.Trace], String), String] {
  let traces : Array[@core.Trace] = []
  let plan : Array[Json] = []
  for scenario in self.scenarios {
    let fixture = scenario.fixture.unwrap_or("sample")
    let items = if fixture == "empty" { [] } else { self.app.items.copy() }
    let start = if fixture == "loadError" { "error" } else { "list" }
    let mut next = 1
    for item in items {
      if item.id >= next {
        next = item.id + 1
      }
    }
    let state : ListState = {
      scene: start,
      items,
      next,
      filter: "all",
      selected: 0,
      draft: "",
    }
    let initial = state.snapshot()
    let visited = [start]
    let steps : Array[Json] = []
    for i, step in scenario.steps {
      let action = step.tap.unwrap_or("input:title")
      let context = "\{scenario.name} step \{i+1}: \{state.scene}.\{action}"
      if state.apply_step(step) is Some(why) {
        return Err(context + " " + why)
      }
      if state.assert_step(step) is Some(why) {
        return Err(context + " " + why)
      }
      visited.push(state.scene)
      steps.push({
        "tap": @json.to_json(action),
        "text": match step.text {
          Some(value) => @json.to_json(value)
          None => @json.null
        },
        "expect": @json.to_json(state.scene),
        "state": state.snapshot(),
      })
    }
    traces.push({
      name: scenario.name,
      visited: FixedArray::from_array(visited),
    })
    plan.push({
      "name": @json.to_json(scenario.name),
      "fixture": @json.to_json(fixture),
      "start": @json.to_json(start),
      "state": initial,
      "steps": @json.to_json(steps),
    })
  }
  Ok((FixedArray::from_array(traces), @json.to_json(plan).stringify()))
}
