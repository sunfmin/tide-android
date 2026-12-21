///|
/// Moonlight HTTP and BiDi listen only on the host. The separate instrumentation
/// APK opens a private ADB reverse stream and owns the fixture actions.
extern "c" fn live_pid() -> Int32 = "getpid"

///|
#derive(FromJson)
priv struct LiveTarget {
  serial : String
  user : String
  nonce : String
  component : String
  started : String
  app : Json
}

///|
priv struct Client {
  session : String
  ws : @websocket.Conn
  interests : Map[String, Array[String]]
  sending : @async.Mutex
}

///|
priv struct Relay {
  link : @socket.Tcp
  address : String
  provider : String
  lock : @async.Mutex
  sessions : Map[String, Bool]
  clients : Map[Int32, Client]
  mut subscriptions : Int32
  mut requests : Int32
  mut last : Int64
}

///|
async fn live(dir : String, serial : String, port : Int32) -> @core.Answer {
  let prep = @process.run(
    "bash",
    [
      "-c",
      device_script + "\n" + live_script + "\n" + android_script,
      "tide-android",
      "live",
      serial,
    ],
    cwd=dir,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  if prep.exit_code != 0 {
    return @core.Answer::refuse(
      Host,
      prep.stderr_text().trim().to_owned(),
      "Use the same device and APKs as tide-android device",
    )
  }
  let phone : LiveTarget = @json.from_json(@json.parse(prep.stdout_text()))
  @signal.set_global_cancellation_signals([SIGINT, SIGTERM, SIGHUP])
  let server = @http.Server(@socket.Addr::parse("127.0.0.1:\{port}"))
  defer server.close()
  let address = server.local_addr().to_string()
  let url = "http://" + address
  let listener = @socket.TcpServer(@socket.Addr::parse("127.0.0.1:0"))
  defer listener.close()
  let channel = "localabstract:tide_android_" + phone.nonce[:32].to_owned()
  let target = ["-s", phone.serial]
  let back = "tcp:" + listener.local_addr().port.to_string()
  let _ = @process.run(
    "adb",
    [..target, "reverse", "--no-rebind", channel, back],
    stdin=Empty,
    stdout=Discard,
  )
  let mut requests = 0
  @async.with_task_group() <| group => {
    group.add_defer(() => {
      let _ = @async.protect_from_cancel(() => {
        @process.run(
          "timeout",
          ["8", "adb", ..target, "reverse", "--remove", channel],
          stdin=Empty,
          stdout=Discard,
          stderr=Discard,
          accepted_exit_code=_ => true,
        )
      }) catch {
        _ => return
      }
    })
    let mut ending = false
    group.spawn_bg(no_wait=true, () => {
      let ran = @process.run(
        "adb",
        [
          ..target,
          "shell",
          "am",
          "instrument",
          "--user",
          phone.user,
          "-w",
          "-r",
          "-e",
          "tide_live",
          phone.nonce,
          phone.component,
        ],
        stdin=Empty,
        stdout=Collect,
        stderr=Collect,
        accepted_exit_code=_ => true,
      )
      if !ending {
        raise Failure(
          "Android live test stopped. Check that the device is unlocked. " +
          ran.stdout_text()[:ran.stdout_text().length().min(520)].to_owned(),
        )
      }
    })
    let (link, runtime) = @async.with_timeout(20000, () => {
      let conn = listener.accept()
      let hello = conn.read_until(b"\n")
      guard hello is Some(bytes) &&
        @json.parse(@utf8.decode_lossy(bytes)) is Object(o) &&
        o.get("secret") is Some(String(key)) &&
        key == phone.nonce[32:].to_owned() &&
        o.get("runtime") is Some(runtime) else {
        conn.close()
        raise Failure("The device handshake did not match")
      }
      (conn, runtime)
    })
    defer link.close()
    let provider = live_version
    let setup : Json = {
      "provider": Json::string(provider),
      "app": phone.app,
      "url": Json::string(url),
    }
    link.write(@utf8.encode(setup.stringify() + "\n"))
    let relay : Relay = {
      link,
      address,
      provider,
      lock: @async.Mutex(),
      sessions: {},
      clients: {},
      subscriptions: 0,
      requests: 0,
      last: @async.now(),
    }
    let running = group.spawn(no_wait=true, () => {
      server.run_forever(
        (req, conn) => relay.route(req, conn),
        allow_failure=true,
        max_connections=16,
      )
    })
    let registration = register_live(phone, url, provider, runtime, dir) catch {
      error => {
        @stdio.stderr.text.write(
          "Moonlight registration unavailable: \{error}\n",
        )
        None
      }
    }
    defer (if registration is Some(path) {
      @fs.remove(path, allow_missing=true) catch {
        _ => ()
      }
    })
    let announce : Json = {
      "serving": Json::string(url),
      "provider": Json::string(provider),
      "runtime": runtime,
      "registered": @json.to_json(registration is Some(_)),
    }
    @stdio.stdout.text.write(announce.stringify() + "\n")
    let mut closed = false
    group.spawn_bg(no_wait=true, () => {
      let _ = @stdio.stdin.drop_all() catch { _ => 0L }
      closed = true
    })
    while !closed && @async.now() - relay.last < 600000L {
      @async.sleep(250)
    }
    ending = true
    requests = relay.requests
    running.cancel()
  }
  Stopped(stopped=url, requests~)
}

///|
async fn register_live(
  phone : LiveTarget,
  url : String,
  provider : String,
  runtime : Json,
  dir : String,
) -> String? {
  let state = match
    (@env.get_env_var("XDG_STATE_HOME"), @env.get_env_var("HOME")) {
    (Some(path), _) if path.has_prefix("/") => path
    (_, Some(home)) => home + "/.local/state"
    _ => return None
  }
  let registry = state + "/moonlight-protocol/providers"
  @fs.mkdir(registry, permission=0o700, recursive=true, allow_existing=true)
  let pid = live_pid()
  let port = url.strip_prefix("http://127.0.0.1:").unwrap()
  let path = "\{registry}/\{pid}-\{port}.json"
  let tmp = path + ".partial"
  let registration : Json = {
    "url": Json::string(url),
    "pid": @json.to_json(pid),
    "profile": "1.5",
    "provider": Json::string(provider),
    "runtimes": [runtime],
    "app": phone.app,
    "package": Json::string(@fs.realpath(dir)),
    "started": Json::string(phone.started),
  }
  @fs.write_text(
    tmp,
    registration.stringify() + "\n",
    create_mode=CreateNew,
    permission=0o600,
  )
  defer @fs.remove(tmp, allow_missing=true)
  @fs.rename(tmp, path, replace=true)
  Some(path)
}

///|
async fn send_live(
  conn : @http.ServerConnection,
  status : Int32,
  body : String,
  html~ : Bool = false,
) -> Unit {
  let bytes = @utf8.encode(body)
  conn.send_response(status, if status == 200 { "OK" } else { "Error" }, extra_headers={
    "Content-Type": if html {
      "text/html; charset=utf-8"
    } else {
      "application/json; charset=utf-8"
    },
    "Content-Length": bytes.length().to_string(),
    "Cache-Control": "no-store",
    "X-Frame-Options": "DENY",
    "X-Content-Type-Options": "nosniff",
    "Content-Security-Policy": "default-src 'none'; img-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'",
  })
  conn.write(bytes)
  conn.end_response()
}

///|
async fn Relay::route(
  self : Relay,
  req : @http.RequestHeader,
  conn : @http.ServerConnection,
) -> Unit {
  let origin = req.headers.get("origin")
  if req.headers.get("host") != Some(self.address) ||
    (origin != None && origin != Some("http://" + self.address)) {
    conn.close()
    return
  }
  let path = req.path.trim_end(chars="/").to_owned()
  let verb = req.meth.to_string()
  self.requests += 1
  if req.headers.get("upgrade") is Some(_) {
    return self.socket(req, conn, path)
  }
  let buffer = Buffer()
  while conn.read() is Some(chunk) {
    if buffer.length() + chunk.length() > 65536 {
      conn.close()
      return
    }
    buffer.write_bytesview(chunk)
  }
  if verb == "GET" && path == "" {
    return send_live(conn, 200, live_viewer, html=true)
  }
  let body : Json = if buffer.length() == 0 {
    {}
  } else {
    @json.parse(
      @utf8.decode_lossy(buffer.to_bytes()),
      reject_duplicate_keys=true,
    ) catch {
      _ =>
        return send_live(
          conn, 400, "{\"value\":{\"error\":\"invalid argument\",\"message\":\"Bad JSON\",\"stacktrace\":\"\"}}",
        )
    }
  }
  guard body is Object(_) else {
    return send_live(
      conn, 400, "{\"value\":{\"error\":\"invalid argument\",\"message\":\"Expected object\",\"stacktrace\":\"\"}}",
    )
  }
  let (status, value) = self.exchange(verb, path, body)
  let reply : Json = { "value": value }
  send_live(conn, status, reply.stringify())
}

///|
async fn Relay::exchange(
  self : Relay,
  verb : String,
  path : String,
  body : Json,
) -> (Int32, Json) {
  self.lock.acquire()
  defer self.lock.release()
  if path != "/status" {
    self.last = @async.now()
  }
  let ask : Json = {
    "method": Json::string(verb),
    "path": Json::string(path),
    "body": body,
  }
  errdefer self.link.close()
  let bytes = @async.with_timeout(90000, () => {
    self.link.write(@utf8.encode(ask.stringify() + "\n"))
    self.link.read_until(b"\n")
  })
  guard bytes is Some(bytes) &&
    @json.parse(@utf8.decode_lossy(bytes), reject_duplicate_keys=true)
    is Object(o) &&
    o.get("status") is Some(code) &&
    o.get("value") is Some(value) else {
    raise Failure("Invalid instrumentation reply")
  }
  let status : Int32 = @json.from_json(code)
  if verb == "POST" &&
    path == "/session" &&
    status == 200 &&
    value is Object(data) &&
    data.get("sessionId") is Some(String(id)) {
    self.sessions[id] = true
  }
  if path.split("/").to_array() is ["", "session", sid, ..] {
    let session = sid.to_owned()
    if (status == 200 && verb == "DELETE" && path == "/session/" + session) ||
      (
        status == 404 &&
        value is Object(problem) &&
        problem.get("error") is Some(String("invalid session id"))
      ) {
      self.sessions.remove(session)
      for client in self.clients.values().collect() {
        if client.session == session {
          client.ws.close()
        }
      }
    }
    if o.get("events") is Some(Array(events)) {
      for event in events {
        if event is Object(fields) && fields.get("method") is Some(String(name)) {
          for client in self.clients.values().collect() {
            if client.session == session &&
              client.interests
              .values()
              .any(names => {
                names.contains(name) || names.contains("moonlight:scene")
              }) {
              client.send(event) catch {
                _ => client.ws.close()
              }
            }
          }
        }
      }
    }
  }
  (status, value)
}

///|
async fn Client::send(self : Client, msg : Json) -> Unit {
  self.sending.acquire()
  defer self.sending.release()
  @async.with_timeout(3000, () => self.ws.send_text(msg.stringify()))
}

///|
async fn Relay::socket(
  self : Relay,
  req : @http.RequestHeader,
  conn : @http.ServerConnection,
  path : String,
) -> Unit {
  guard path.strip_prefix("/session/") is Some(sid) &&
    self.sessions.contains(sid.to_owned()) else {
    return send_live(conn, 404, "{}")
  }
  let ws = @websocket.Conn::from_http_server(req, conn)
  self.subscriptions += 1
  let key = self.subscriptions
  let client : Client = {
    session: sid.to_owned(),
    ws,
    interests: {},
    sending: @async.Mutex(),
  }
  self.clients[key] = client
  defer self.clients.remove(key)
  defer ws.close()
  while self.sessions.contains(client.session) {
    let msg = ws.recv() catch { _ => break }
    let raw = msg.text.read_all() catch { _ => break }
    if raw.length() > 65536 {
      break
    }
    let request = @json.parse(raw, reject_duplicate_keys=true) catch {
      _ => Json::null()
    }
    let id = if request is Object(o) {
      o.get("id").unwrap_or(Json::null())
    } else {
      Json::null()
    }
    let reply : Json = try {
      let result = self.bidi(client, request)
      { "type": "success", "id": id, "result": result }
    } catch {
      err => {
        let reason = err.to_string()
        let code = if reason.contains("unknown command") {
          "unknown command"
        } else {
          "invalid argument"
        }
        {
          "type": "error",
          "id": id,
          "error": Json::string(code),
          "message": Json::string(reason),
        }
      }
    }
    client.send(reply)
  }
}

///|
fn Relay::bidi(self : Relay, client : Client, request : Json) -> Json raise {
  guard request is Object(o) &&
    o.get("method") is Some(String(verb)) &&
    o.get("params") is Some(Object(params)) else {
    raise Failure("Invalid BiDi command")
  }
  if verb == "session.status" {
    return { "ready": true, "message": Json::string(self.provider) }
  }
  if verb == "session.unsubscribe" && params.get("subscriptions") is Some(ids) {
    let names : Array[String] = @json.from_json(ids)
    if names.is_empty() || names.any(id => !client.interests.contains(id)) {
      raise Failure("Unknown subscription")
    }
    for id in names {
      client.interests.remove(id)
    }
    return {}
  }
  if verb != "session.subscribe" && verb != "session.unsubscribe" {
    raise Failure("unknown command")
  }
  guard params.get("events") is Some(events) &&
    !params.contains("contexts") &&
    !params.contains("userContexts") else {
    raise Failure("Specify scene events")
  }
  let names : Array[String] = @json.from_json(events)
  let supported = [
    "moonlight:scene", "moonlight:scene.frame", "moonlight:scene.action", "moonlight:scene.reloaded",
  ]
  if names.is_empty() || names.any(name => !supported.contains(name)) {
    raise Failure("Unsupported event")
  }
  if verb == "session.subscribe" {
    self.subscriptions += 1
    let subscription = "sub-\{self.subscriptions}"
    client.interests[subscription] = names
    return { "subscription": Json::string(subscription) }
  }
  let mut found = false
  for id in client.interests.keys().collect() {
    let previous = client.interests[id]
    let left = previous.filter(name => !names.contains(name))
    if left.length() < previous.length() {
      found = true
      if left.is_empty() {
        client.interests.remove(id)
      } else {
        client.interests[id] = left
      }
    }
  }
  if !found {
    raise Failure("No matching subscriptions")
  }
  {}
}
