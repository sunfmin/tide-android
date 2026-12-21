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

## Storage regression

After `device` installs both APKs, run this opt-in check from the Tide Android checkout using the app ID and an authorized serial.

```sh
tests/todo-storage.sh org.example.tasks "$ANDROID_SERIAL"
```

Two instrumentation processes use the normal storage class with a dedicated test preference file. The first creates and completes a task. The next checks the saved value, draft restoration, deletion, ID reuse prevention and recovery from malformed storage. The test clears only its own temporary data.
