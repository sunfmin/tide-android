# Live Android scenes

`tide-android live` runs a loopback WebDriver endpoint, a small browser viewer and a temporary Moonlight provider for one installed Compose starter. It uses a local test APK, Android instrumentation, and the same semantic tags as `device`.

## Quick start

```sh
tide-android new Tasks --template todo
tide-android device Tasks --serial "$ANDROID_SERIAL"
tide-android live Tasks --serial "$ANDROID_SERIAL"
```

The first JSON line includes `serving`, a URL such as `http://127.0.0.1:49152`. Open the printed address in a browser on the computer running the CLI. Keep the Android test activity visible and the phone unlocked. Pick a scene and appearance, click a button in the image or control list, and use the title field to enter sample text. Each action requests a fresh inspection and PNG. Pressing refresh requests another. Changing the scenario or variant resets the session to that checkpoint.

The CLI can also run in Linux on the test phone. On one screen, switching to a browser takes focus from the app. Use a local command-line client in that setup, or use an attached phone with the CLI and browser on a computer. The test activity keeps the screen awake while visible. A user can still lock it. The endpoint listens only on loopback. Other local processes can create fixture sessions while it runs. Only use a trusted host.

`live` verifies the SHA-256 of both installed APKs against the project. It serves those builds. After editing project sources or scenarios, stop it and run `device` again. The CLI accepts `--port` for a fixed local port. Close standard input to stop and receive the request count. Ctrl+C also stops the endpoint. It times out after ten minutes without a scene request. The host removes its own registration and ADB reverse mapping on exit.

## What a client can use

The [Moonlight 1.5 profile](https://github.com/sunfmin/moonlight-protocol/tree/2353536f0835c971b9db7daa1ef1d2d6963d8cd3) defines the wire format. This Android implementation covers the paths below. Its UI tests use the actual Todo starter and Walk scene graph. It does not include the protocol repository's synthetic conformance app.

| Operation | Support |
| --- | --- |
| Discovery | `GET /status` and the provider registry under `$XDG_STATE_HOME/moonlight-protocol/providers/` or `~/.local/state/moonlight-protocol/providers/` |
| Session | `POST /session`, `DELETE /session/{id}`, window handle, timeouts, profile negotiation and Android target selection |
| Scene | Under `/session/{id}/moonlight/`, GET `scenarios`, `state`, `inspect`, `capture` and POST `select`, `reset`, `reload` |
| Control | Find with `moonlight:semantic-id`, inspect text, label, role, bounds and state, click enabled controls, clear and type a title |
| Input | Single pointer clicks, key entry into a selected title field and vertical scrolling on the scene's scrollable column |
| Capture | Base64 PNG for the window or a visible control, plus dimensions, state and SHA-256 for a scene capture |
| Events | Request `webSocketUrl: true`, then subscribe via BiDi to `moonlight:scene` or its `.action`, `.frame` and `.reloaded` events |

For Todo, `sample`, `empty` and `loadError` are entry points. Walk starts at `home`. `case-1-2` means the first test after step two. These checkpoint numbers track the order of installed scenarios. Use explicit semantic IDs such as `add`, `title`, `save`, `toggle-1` and `edit-1` when driving a scene. Request fresh element references after changing scenarios, resetting or reloading. Reload reconstructs the current session from the installed snapshot and actions.

```sh
# Set URL to the serving value while the first terminal is running.
curl -fsS "$URL/status"
sid=$(curl -fsS -H 'Content-Type: application/json' -d '{"capabilities":{"alwaysMatch":{"moonlight:profile":"1.5"}}}' "$URL/session" | jq -r .value.sessionId)
curl -fsS "$URL/session/$sid/moonlight/inspect" | jq '.value.controls[].semanticId'
curl -fsS "$URL/session/$sid/moonlight/capture" | jq -r .value.image | base64 -d > scene.png
curl -fsS -X DELETE "$URL/session/$sid"
```

## Isolation and limits

The phone has one foreground window. Commands run serially. Switching sessions restores that session's fixture and input history, which can take longer for a deep checkpoint. Use the client for input while live. Touching the physical screen can change the displayed fixture outside the session history. Up to eight sessions and 100 user actions per session are kept in memory. Idle sessions expire after ten minutes. Operations have immediate lookup semantics. A client that needs polling can retry a lookup. Browser navigation, arbitrary scripts, other apps, system input and screen-wide capture are outside the interface.

The normal app needs no network permission. Only the test APK opens an Android local socket using a one-run channel. The host verifies the handshake and accepts HTTP requests on `127.0.0.1` with a matching host and, for browser requests, a matching origin. The provider advertises the app project, package path and a credential-free GitHub HTTPS origin. For an unpublished starter it reports the template repository and an empty source root. Registration is local. The host writes no session images or entered titles to disk. The client can save what it sees, so use invented data.

## Hardware test

With Node.js 22+ and the standard Todo demo installed through `device`, run from the repository root.

```sh
node tests/live.mjs "$(command -v tide-android)" Tasks "$ANDROID_SERIAL"
```

This runs two isolated sessions on the test device, checks cross-session and expired handles, verifies the captured PNG digest, exercises event subscriptions, closes the provider and checks registry cleanup.

To compare every checkpoint, append the path to the `report.json` of a reviewed `light` or `all` gallery. Keep the phone in the same orientation with the same display settings.
