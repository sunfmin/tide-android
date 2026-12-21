# Tide Todo

`tide-android new Tasks --template todo --id org.example.tasks` creates a Compose application and editable tests. Use `--ui compose` or omit the toolkit. The generated app has five pages, with titles in `assets/app.json`. Edit the Kotlin code in `src/` to change layout or behavior. The MoonBit reference model and the Compose checks must agree with any new behavior.

## Test data and actions

Every case in `scenarios.json` has a unique name and a nonempty list of steps. The optional `fixture` selects `sample` (default), `empty`, or `loadError`. The last option simulates the first read failing and allows recovery via `retry`. Each case begins fresh. Only debug fixture launches read the sample items. Normal launches use a separate private list and start empty.

```json
{
  "name": "first-task",
  "fixture": "empty",
  "steps": [
    {"tap": "add", "expect": "create", "check": {"saveEnabled": false}},
    {"input": "title", "text": "预约球场", "expect": "create"},
    {"tap": "save", "expect": "list", "check": {"id": 1, "title": "预约球场", "done": false}},
    {"tap": "toggle-1", "expect": "list", "check": {"id": 1, "done": true}}
  ]
}
```

| Page | Supported actions |
| --- | --- |
| `list` | `all`, `open`, `done`, `add`, `edit-<id>`, `toggle-<id>` |
| `create` | Replace the title using `input` and `text`, then `save` or `cancel` |
| `edit` | The same editing controls plus `delete` |
| `confirm` | `keep` returns to the draft. `remove` deletes the selected task |
| `error` | `retry` reloads the list |

Task IDs are positive integers. New tasks get the next unused ID and appear first. Creating an item resets the filter to all. Editing preserves completion. Titles are single-line strings up to 120 UTF-16 units, trimmed when saved. Blank titles disable saving.

Every step specifies `expect` for the next page. Optional `check` fields describe the expected model after that step.

| Field | Meaning |
| --- | --- |
| `id` | The item must exist. Optionally verify its `title` and `done` |
| `absent` | This item ID must no longer exist |
| `count` | Number of tasks including filtered-out items |
| `visible` | Ordered list of task IDs matching the current filter |
| `draft`, `saveEnabled` | Exact input value and whether it can be saved |

`check` validates the schema. `replay` simulates interactions and checks assertions. `device` runs those same cases in the installed app with fresh in-memory data for each case. Each step compares the actual controls with the reference model, even when a step omits `check`. The test APK includes fixture data. Keep private task details out of test fixtures and screenshot reports.

## Record a scenario on the phone

在「Tide 待办」首页点「录制」，确认后进入独立的示例清单。红点旁显示步数。试着新增一项、输入示例标题、点「保存」，最后点录制栏里的「完成」。点「放弃」可以退出并丢弃这次操作。录制只在调试版可用。

Use the installed Todo debug APK from this project. The button starts with sample data. To record an empty list or the first-load failure, launch one of the other fixtures with the CLI. As with `device`, specify `--serial` or `ANDROID_SERIAL` when several phones are connected.

```sh
tide-android device Tasks
tide-android record Tasks --fixture empty
# Perform the steps and tap 完成 on the phone.
tide-android record Tasks --mode list
tide-android record Tasks --mode import --name create-from-empty
tide-android replay Tasks
tide-android device Tasks
```

`list` returns saved IDs, newest first. Import defaults to the latest recording. Add `--take <ID>` to select an older one. If you omit the name, the ID becomes the scenario name. The CLI checks the entire proposed test file against the reference model and refuses duplicate names or mismatches before replacing `scenarios.json`. Previous scenarios and the saved recording stay available. Review the diff before committing it.

The red bar records up to 100 semantic actions. Consecutive edits of a title become one input with the final text, even if the edit is later cancelled. The app saves the recording to its private `files/tide-recordings/` directory when you tap 完成. Only fixture actions and expected state are recorded. Use fictitious titles, since recordings, imported test files and subsequent test images can contain those titles. Recording never reads the personal list, captures other apps, accesses the microphone or uploads data.

## Storage regression

After `device` installs both APKs, run this opt-in check from the Tide Android checkout using the app ID and an authorized serial.

```sh
tests/todo-storage.sh org.example.tasks "$ANDROID_SERIAL"
```

Two instrumentation processes use the normal storage class with a dedicated test preference file. The first creates and completes a task. The next checks the saved value, draft restoration, deletion, ID reuse prevention and recovery from malformed storage. The test clears only its own temporary data.
