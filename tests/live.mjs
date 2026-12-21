#!/usr/bin/env node
// Optional hardware regression. Node 22+, an authorized device, and a fresh Todo
// starter installed with device. No browser, network service, or npm dependency.
import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { createHash } from 'node:crypto'
import { mkdtemp, readdir, readFile, rm } from 'node:fs/promises'
import { createInterface } from 'node:readline'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { once } from 'node:events'
import { setTimeout as pause } from 'node:timers/promises'

const [cli, project, serial] = process.argv.slice(2)
if (!cli || !project || !serial) throw Error('usage: node tests/live.mjs CLI TODO_DIR SERIAL')
const state = await mkdtemp(join(tmpdir(), 'tide-live-'))
const registry = join(state, 'moonlight-protocol', 'providers')
const child = spawn(cli, ['live', project, '--serial', serial], {
  env: { ...process.env, XDG_STATE_HOME: state },
  stdio: ['pipe', 'pipe', 'inherit']
})
const exit = once(child, 'exit')
const lines = createInterface({ input: child.stdout })[Symbol.asyncIterator]()
const timeout = setTimeout(() => child.kill('SIGTERM'), 100000)
let ws
try {
  const first = JSON.parse((await lines.next()).value)
  assert.ok(first.serving, first.error)
  const url = first.serving
  assert.match(url, /^http:\/\/127\.0\.0\.1:[0-9]+$/)
  const registration = JSON.parse(await readFile(join(registry, child.pid + '-' + new URL(url).port + '.json')))
  assert.equal(registration.url, url)
  assert.equal(registration.provider, first.provider)
  const ask = async (path, body, method=body ? 'POST' : 'GET', expected=200) => {
    const r = await fetch(url+path, { method, body: body ? JSON.stringify(body) : undefined,
      headers: { 'content-type':'application/json' }, signal: AbortSignal.timeout(25000) })
    const { value } = await r.json()
    assert.equal(r.status, expected, value?.message || path)
    return value
  }
  assert.match(await (await fetch(url)).text(), /Tide Android/)
  await assert.rejects(fetch(url + '/session', { method:'POST', headers:{ Origin:'https://example.org' }, body:'{}' }))
  const status = await ask('/status')
  assert.deepEqual(status['moonlight:runtimes'], registration.runtimes)
  const runtime = status['moonlight:runtimes'][0]
  assert.equal(runtime.platform, 'android')
  const create = (caps, status=200) => ask('/session', {capabilities:{alwaysMatch:caps}}, 'POST',status)
  assert.equal((await create({'moonlight:profile':'2.0'},500)).data.reason, 'version-skew')
  assert.equal((await create({'moonlight:target':{platform:'ios',deviceFamily:'iphone'}},500)).data.reason, 'target-unavailable')
  const target = {platform:'android',deviceFamily:runtime.deviceFamily}
  const a = await create({webSocketUrl:true,'moonlight:profile':'1.5','moonlight:target':target})
  const home = '/session/' + a.sessionId
  assert.deepEqual(a.capabilities['moonlight:app'], registration.app)
  const element = async (p, name) => {
    const data = await ask(p + '/element', { using:'moonlight:semantic-id', value:name })
    return p + '/element/' + data['element-6066-11e4-a52e-4f735466cecf']
  }
  const inspect = p => ask(p+'/moonlight/inspect')
  const events = []
  ws = new WebSocket(a.capabilities.webSocketUrl)
  ws.addEventListener('message', e => events.push(JSON.parse(e.data)))
  await once(ws,'open')
  ws.send(JSON.stringify({id:1,method:'session.subscribe',params:{events:['moonlight:scene']}}))
  await once(ws,'message')
  assert.equal(events[0].type,'success')
  const scenarios = (await ask(home+'/moonlight/scenarios')).scenarios
  assert.equal(scenarios[0].id, 'sample')
  assert.ok(scenarios.some(s => s.id==='case-1-2'))
  const add = await element(home,'add')
  const crop = Buffer.from(await ask(add+'/screenshot'), 'base64')
  assert.equal(crop.toString('ascii',1,4),'PNG')
  await ask(add+'/click',{})
  const title = await element(home,'title')
  const save = await element(home,'save')
  assert.equal(await ask(save+'/enabled'),false)
  assert.equal((await ask(save+'/click',{},'POST',400)).error,'element not interactable')
  await ask(title+'/value',{text:'看看潮汐表'})
  assert.equal(await ask(save+'/enabled'),true)
  const b = await create({'moonlight:scenario':'empty'})
  const empty = '/session/'+b.sessionId
  const wrong = title.replace(home, empty)
  assert.equal((await ask(wrong+'/clear',{},'POST',404)).data.reason,'foreign-handle')
  const visible = async p => (await inspect(p)).controls.filter(c=>c.semanticId.startsWith('edit-'))
  assert.equal((await visible(empty)).length,0)
  assert.equal(await ask(title+'/text'),'看看潮汐表')
  await ask(save+'/click',{})
  assert.equal((await visible(home))[0].label,'看看潮汐表')
  const check = await element(home, 'toggle-4')
  await ask(check+'/click',{})
  assert.equal((await visible(empty)).length,0)
  assert.equal(await ask(check+'/selected'),true)
  const settled = await ask(home+'/moonlight/capture')
  assert.equal((await ask(home+'/moonlight/capture')).digest,settled.digest)
  const refreshed = await ask(home+'/moonlight/reload',{})
  assert.equal(refreshed.generation,2)
  assert.equal((await ask(check+'/selected',undefined,'GET',404)).data.reason,'stale-generation')
  assert.equal(await ask(await element(home,'toggle-4')+'/selected'),true)
  const variant = scenarios[0].variants.find(v => v.appearance==='dark')
  await ask(home+'/moonlight/select',{scenario:'case-1-2',variant})
  const capture = await ask(home+'/moonlight/capture')
  const image = Buffer.from(capture.image,'base64')
  assert.equal('sha256:' + createHash('sha256').update(image).digest('hex'),capture.digest)
  assert.equal(image.readUInt32BE(16),capture.pixelWidth)
  assert.equal(image.readUInt32BE(20),capture.pixelHeight)
  assert.deepEqual(capture.state.variant,variant)
  assert.deepEqual(capture.state.observation.target,target)
  assert.equal(capture.state.scenario,'case-1-2')
  await ask(home+'/moonlight/reset',{})
  await pause(80)
  const actionEvents = events.filter(e=>e.method==='moonlight:scene.action')
  assert.deepEqual(actionEvents.map(e=>e.params.action.semanticId),['add','title','save','toggle-4'])
  assert.deepEqual(events.filter(e=>e.method==='moonlight:scene.frame').map(e=>e.params.frame),[2,3,4,5,6,7,8])
  assert.ok(events.some(e=>e.method==='moonlight:scene.reloaded'))
  ws.close()
  // Optional exact comparison with a previously reviewed light or all report.
  const report = process.argv[5]
  if (report) {
    const run = JSON.parse(await readFile(report))
    assert.equal(run.passed,true)
    assert.ok(['light','all'].includes(run.variant))
    const frames = run.frames.filter(frame=>!frame.variant || frame.variant==='light')
    for (const {id} of scenarios) {
      const parts = /^case-(\d+)-(\d+)$/.exec(id)
      const start = {sample:'create-item',empty:'first-task',loadError:'recover-load'}[id]
      const ref = parts ? frames.find(f=>f.caseIndex===Number(parts[1])-1 && f.step===Number(parts[2]))
        : frames.find(f=>f.scenario===start && f.step===0)
      assert.ok(ref, 'No reference for '+id)
      assert.match(ref.png,/^(light\/)?[0-9]+\.png$/)
      await ask(home+'/moonlight/select',{scenario:id,variant:scenarios[0].variants[0]})
      const image = Buffer.from((await ask(home+'/moonlight/capture')).image,'base64')
      assert.ok(image.equals(await readFile(join(dirname(report),ref.png))), 'Different PNG at '+id)
    }
    console.log('Matched all '+scenarios.length+' checkpoints to the approved gallery.')
  }
  for (const p of [home,empty]) {
    await ask(p,undefined,'DELETE')
    assert.equal((await ask(p+'/moonlight/state',undefined,'GET',404)).error,'invalid session id')
  }
  child.stdin.end()
  const stopped = JSON.parse((await lines.next()).value)
  assert.equal(stopped.stopped,url)
  assert.equal((await exit)[0],0)
  assert.deepEqual(await readdir(registry),[])
  console.log('Android live sessions, semantic controls, BiDi, captures, registration and cleanup passed.')
} finally {
  clearTimeout(timeout)
  ws?.close()
  if (child.exitCode===null) child.kill('SIGTERM')
  await exit
  await rm(state,{recursive:true,force:true})
}
