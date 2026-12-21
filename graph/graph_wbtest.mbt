///|
fn example() -> App {
  let actions : Array[Action] = [{ id: "next", label: "前进", to: "end", }]
  let first : Scene = { title: "Start", kicker: "", body: "", actions, }
  let last : Scene = {
    ..first,
    title: "End",
    actions: [{ id: "again", label: "重来", to: "start", }],
  }
  { name: "Demo", start: "start", scenes: { "start": first, "end": last }, }
}

///|
fn route() -> Scenario {
  {
    name: "round-trip",
    steps: [{ tap: "next", expect: "end", }, { tap: "again", expect: "start", }],
  }
}

///|
test "replay starts fresh, follows cycles and returns every visited scene" {
  let app = example()
  let cases = [Scenario::{ name: "first", steps: [route().steps[0]], }, route()]
  assert_eq(app.validate(cases), None)
  guard app.replay(cases) is Ok(traces) else { fail("replay failed") }
  assert_eq(traces[0].visited, ["start", "end"])
  assert_eq(traces[1].visited, ["start", "end", "start"])
}

///|
test "a mismatch names the scenario, step, action, expectation and actual scene" {
  let changed = route()
  changed.steps[1] = { tap: "again", expect: "end", }
  assert_eq(
    example().replay([changed]),
    Err("round-trip step 2: end.again expected end, got start"),
  )
  changed.steps[1] = { tap: "next", expect: "end", }
  assert_eq(
    example().replay([changed]),
    Err("round-trip step 2: end.next unavailable"),
  )
}

///|
test "invalid graph fails even if the path is not tested" {
  let app = example()
  app.scenes["unused"] = app.scenes["end"]
  assert_eq(app.validate([route()]), Some("unreachable scene: unused"))
  app.scenes["start"].actions[0] = { id: "go", label: "选择", to: "lost", }
  assert_eq(app.validate([route()]), Some("start.go: no destination lost"))
  assert_eq(
    App::{ ..app, start: "missing", }.validate([route()]),
    Some("unknown start: missing"),
  )
}

///|
test "ambiguous button labels and IDs are refused" {
  let app = example()
  let actions = app.scenes["start"].actions
  actions.push({ id: "next", label: "Other", to: "end", })
  assert_eq(
    app.validate([route()]),
    Some("start: invalid or duplicate action: next"),
  )
  actions[1] = { id: "other", label: " 前进 ", to: "end", }
  assert_eq(
    app.validate([route()]),
    Some("start: empty or duplicate button:  前进 "),
  )
}

///|
test "refuse missing, empty or duplicate scenarios" {
  let app = example()
  assert_eq(app.validate([]), Some("no scenarios"))
  assert_eq(
    app.validate([{ name: "empty", steps: [], }]),
    Some("empty: no steps"),
  )
  assert_eq(
    app.validate([route(), route()]),
    Some("empty or duplicate scenario: round-trip"),
  )
}

///|
test "application IDs cannot escape the manifest attribute" {
  assert_true(valid_package("org.example.walk_2"))
  for
    id in ["com", ".x", "org.", "org..demo", "com.1a", "org.A", "org.fake\"/>"] {
    assert_false(valid_package(id))
  }
}
