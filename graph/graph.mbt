///|
#derive(FromJson, ToJson)
pub(all) struct App {
  name : String
  start : String
  scenes : Map[String, Scene]
}

///|
#derive(FromJson, ToJson)
pub(all) struct Scene {
  kicker : String
  title : String
  body : String
  actions : Array[Action]
}

///|
#derive(FromJson, ToJson)
pub(all) struct Action {
  id : String
  label : String
  to : String
}

///|
#derive(FromJson)
pub(all) struct Scenario {
  name : String
  steps : Array[Step]
}

///|
#derive(FromJson)
pub(all) struct Step {
  tap : String
  expect : String
}

///|
fn identifier(s : String) -> Bool {
  !s.is_empty() &&
  s.iter().all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_' | '-'))
}

///|
pub fn valid_package(id : String) -> Bool {
  id.length() <= 150 &&
  id.contains(".") &&
  id
  .split(".")
  .all(part => {
    !part.is_empty() &&
    part[0] is ('a'..<='z') &&
    part.iter().all(c => c is ('a'..<='z' | '0'..<='9' | '_'))
  })
}

///|
/// Validate edges before following them. Cycles (including restarting) are allowed.
pub fn App::validate(self : App, scenarios : Array[Scenario]) -> String? {
  if self.name.trim().is_empty() {
    return Some("empty app name")
  }
  if !self.scenes.contains(self.start) {
    return Some("unknown start: " + self.start)
  }
  for id, scene in self.scenes {
    if !identifier(id) {
      return Some("invalid scene ID: " + id)
    }
    if scene.title.trim().is_empty() {
      return Some(id + ": empty title")
    }
    let ids = Set([])
    let labels = Set([])
    for a in scene.actions {
      if !identifier(a.id) || ids.contains(a.id) {
        return Some(id + ": invalid or duplicate action: " + a.id)
      }
      let label = a.label.trim().to_owned()
      if label.is_empty() || labels.contains(label) {
        return Some(id + ": empty or duplicate button: " + a.label)
      }
      ids.insert(a.id)
      labels.insert(label)
      if !self.scenes.contains(a.to) {
        return Some(id + "." + a.id + ": no destination " + a.to)
      }
    }
  }
  let seen = Set([])
  let queue = [self.start]
  seen.insert(self.start)
  for i = 0; i < queue.length(); i = i + 1 {
    for a in self.scenes[queue[i]].actions {
      if !seen.contains(a.to) {
        seen.insert(a.to)
        queue.push(a.to)
      }
    }
  }
  for id, _ in self.scenes {
    if !seen.contains(id) {
      return Some("unreachable scene: " + id)
    }
  }
  if scenarios.is_empty() {
    return Some("no scenarios")
  }
  let names = Set([])
  for test_case in scenarios {
    if test_case.name.trim().is_empty() || names.contains(test_case.name) {
      return Some("empty or duplicate scenario: " + test_case.name)
    }
    names.insert(test_case.name)
    if test_case.steps.is_empty() {
      return Some(test_case.name + ": no steps")
    }
    for step in test_case.steps {
      if !identifier(step.tap) || !identifier(step.expect) {
        return Some(test_case.name + ": invalid tap or expect ID")
      }
    }
  }
  None
}

///|
pub fn App::replay(
  self : App,
  scenarios : Array[Scenario],
) -> Result[FixedArray[@core.Trace], String] {
  let traces = []
  for scenario in scenarios {
    let mut current = self.start
    let visited = [current]
    for i, step in scenario.steps {
      let context = "\{scenario.name} step \{i + 1}: \{current}.\{step.tap}"
      guard self.scenes.get(current) is Some(scene) &&
        scene.actions.search_by(a => a.id == step.tap) is Some(index) else {
        return Err(context + " unavailable")
      }
      current = scene.actions[index].to
      if current != step.expect {
        return Err(context + " expected " + step.expect + ", got " + current)
      }
      visited.push(current)
    }
    traces.push(@core.Trace::{
      name: scenario.name,
      visited: FixedArray::from_array(visited),
    })
  }
  Ok(FixedArray::from_array(traces))
}
