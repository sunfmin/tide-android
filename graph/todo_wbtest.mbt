///|
fn demo_list(story : String) -> TodoProject raise {
  let app : Json = {
    "kind": "todo",
    "name": "Demo",
    "start": "list",
    "scenes": {
      "list": { "title": "List" },
      "create": { "title": "Create" },
      "edit": { "title": "Edit" },
      "confirm": { "title": "Confirm" },
      "error": { "title": "Error" },
    },
    "items": [{ "id": 7, "title": "Read", "done": true }],
  }
  TodoProject::read(app, @json.parse(story, reject_duplicate_keys=true))
}

///|
test "todo creation trims a title and produces independent snapshots" {
  let project = demo_list(
    (
      #|[{"name":"add","steps":[
      #|  {"tap":"add","expect":"create","check":{"saveEnabled":false}},
      #|  {"input":"title","text":"   去海边  ","expect":"create","check":{"draft":"   去海边  ","saveEnabled":true}},
      #|  {"tap":"save","expect":"list","check":{"visible":[8,7],"id":8,"title":"去海边","done":false}}
      #|]},{"name":"fresh","steps":[{"tap":"all","expect":"list","check":{"count":1,"visible":[7]}}]}]
    ),
  )
  guard project.replay() is Ok((trace, plan)) else { fail("replay failed") }
  assert_eq(trace[0].visited, ["list", "create", "create", "list"])
  assert_true(plan.contains("\"text\":\"   去海边  \""), msg=plan)
  guard project.replay() is Ok((_, again)) else { fail("second replay failed") }
  assert_eq(plan, again)
}

///|
test "todo refuses interactions with hidden or missing rows" {
  let project = demo_list(
    (
      #|[{"name":"hidden","steps":[{"tap":"open","expect":"list","check":{"visible":[]}},
      #|  {"tap":"edit-7","expect":"edit"}]}]
    ),
  )
  guard project.replay() is Err(reason) else { fail("edited a hidden item") }
  assert_eq(reason, "hidden step 2: list.edit-7 unavailable")
}

///|
test "todo input cannot bypass a disabled save or the confirmation page" {
  let empty = demo_list(
    (
      #|[{"name":"blank","steps":[{"tap":"add","expect":"create"},
      #|  {"input":"title","text":"   ","expect":"create"},{"tap":"save","expect":"list"}]}]
    ),
  )
  guard empty.replay() is Err(reason) else { fail("saved whitespace") }
  assert_eq(reason, "blank step 3: create.save save disabled")
  let remove = demo_list(
    (
      #|[{"name":"remove","steps":[{"tap":"edit-7","expect":"edit"},{"tap":"remove","expect":"list"}]}]
    ),
  )
  assert_true(remove.replay() is Err(_))
}

///|
test "todo reports a failed state assertion even when the page is unchanged" {
  let project = demo_list(
    (
      #|[{"name":"incorrect","steps":[{"tap":"toggle-7","expect":"list","check":{"id":7,"done":true}}]}]
    ),
  )
  guard project.replay() is Err(reason) else {
    fail("wrong task state accepted")
  }
  assert_eq(reason, "incorrect step 1: list.toggle-7 item 7 done differs")
}

///|
test "todo models error recovery, cancelling deletion and editing a completed row" {
  let project = demo_list(
    (
      #|[{"name":"retry","fixture":"loadError","steps":[
      #|  {"tap":"retry","expect":"list"},{"tap":"edit-7","expect":"edit","check":{"draft":"Read"}},
      #|  {"input":"title","text":"Read a book","expect":"edit"},{"tap":"delete","expect":"confirm"},
      #|  {"tap":"keep","expect":"edit","check":{"draft":"Read a book"}},
      #|  {"tap":"save","expect":"list","check":{"id":7,"title":"Read a book","done":true}},
      #|  {"tap":"edit-7","expect":"edit"},{"tap":"delete","expect":"confirm"},
      #|  {"tap":"remove","expect":"list","check":{"count":0,"absent":7}}
      #|]}]
    ),
  )
  guard project.replay() is Ok((result, _)) else { fail("retry failed") }
  assert_eq(result[0].visited[0], "error")
}

///|
test "todo invalid input and unknown assertions cannot silently pass" {
  for
    step in [
      "{\"tap\":\"all\",\"expect\":\"list\",\"check\":{\"don\":false}}", "{\"tap\":\"all\",\"expect\":\"list\",\"check\":{\"done\":true}}",
      "{\"tap\":\"all\",\"expect\":\"list\",\"check\":{\"count\":null}}", "{\"input\":\"title\",\"text\":\"a\\nb\",\"expect\":\"edit\"}",
      "{\"tap\":\"add\",\"input\":\"title\",\"text\":\"x\",\"expect\":\"list\"}",
    ] {
    let parsed = Some(
      demo_list("[{\"name\":\"bad\",\"steps\":[" + step + "]}]"),
    ) catch {
      _ => None
    }
    assert_true(parsed is None, msg=step)
  }
}
