import { createPage } from "./core.js"

// The page's data and actions. It draws nothing: the plugins do, from this data. `roam/data.blood` describes it.
// Says which conversation is on screen, because someone can have a role in only that session.
const post = (path, body) => fetch(path, { method: "POST", headers: { "X-Roam": "1", "X-Roam-At": current?.conversation ?? "roam", "Content-Type": "application/json" }, body: JSON.stringify(body ?? {}) })

const safe = location.pathname === "/safe" // shows only the built-in plugins
let sessions = []
let current = null // the session on screen, with the log of one of its conversations as far as it has been read
let signIn = { step: "", url: "", problem: "" }

const failed = async (res) => ({ ok: false, lost: !res, refused: res?.status === 403, value: (await res?.text()) || "The server can't be reached" })
// Sends something and answers how it went. An answer that isn't JSON is only text.
async function ask(path, body) {
  const res = await post(path, body).catch(() => null)
  if (!res?.ok) return failed(res)
  const text = await res.text()
  try {
    return { ok: true, answer: text ? JSON.parse(text) : null }
  } catch {
    return { ok: true, answer: text }
  }
}
async function get(path, old) {
  const res = await fetch(path).catch(() => null)
  return res?.ok ? res.json() : old
}

// What the page gives plugins is a part of the contract in `host/core.blood`. When a version of it changes that, its step is here, so plugins that
// were built with an older one still get what they know: { 2: { older: { session: (s) => s as in version 1 }, newer: { "roam/say": (args) => args of version 2 } } }.
// The names are those of the data and calls, "item" and "access" for all of theirs, and "given/SLOT" for what a slot gives.
const STEPS = {}
let today = 1 // the version of this Roam
const stepName = (name) => (/^(item|access)\//.test(name) ? name.split("/")[0] : name)
function older(knows, name, value) {
  for (let v = today; v > knows; v--) if (value != null) value = STEPS[v]?.older?.[stepName(name)]?.(value) ?? value
  return value
}
function newer(knows, name, value) {
  for (let v = knows + 1; v <= today; v++) value = STEPS[v]?.newer?.[name]?.(value) ?? value
  return value
}

const versions = new Map()
const broken = new Set()
const page = createPage(document.getElementById("page"), {
  call,
  version: () => today,
  older,
  newer,
  need: load,
  report(plugin, error) {
    const version = versions.get(plugin) ?? ""
    if (broken.has(`${plugin} ${version}`)) return
    broken.add(`${plugin} ${version}`)
    console.error(plugin, error)
    post("/api/broke", { plugin, version, error: String(error) }).catch(() => {})
  },
  // What parts remember, such as a half-written message, survives a reload of the page.
  saved: safe ? [] : JSON.parse(sessionStorage.getItem("states") ?? "[]"),
})
addEventListener("pagehide", () => {
  if (!safe) sessionStorage.setItem("states", JSON.stringify([...page.states]))
})

// ---- The session on screen

const publicPart = (s) => s && { id: s.id, title: s.title, cwd: s.cwd, created: s.created, conversation: s.conversation, others: s.others, model: s.model, level: s.level, busy: s.busy, project: s.project, role: s.role, on: s.on, state: s.state, touched: s.touched, answered: s.answered, read: s.read }

// A time on the person's own clock, with the day when it isn't today.
function clock(ms) {
  const at = new Date(ms)
  const time = at.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })
  return at.toDateString() === new Date().toDateString() ? time : `${at.toLocaleDateString([], { day: "numeric", month: "short" })}, ${time}`
}

const NOBODY = { kind: "", id: "", name: "" }

// Puts one event of the log into the session's items. `changed` collects the data that must be drawn again.
function take(s, e, changed) {
  const add = (item) => {
    const key = String(s.next++)
    s.items.push((changed[`item/${key}`] = { key, id: String(s.lines), at: e.at ?? 0, session: s.id, conversation: s.conversation, ...item }))
    return s.items.at(-1)
  }
  const more = (kind) => {
    const old = s.items.at(-1)
    const item = old?.live && old.kind === kind ? old : add({ kind, text: "", live: true })
    item.text += e.text
    changed[`item/${item.key}`] = item
  }
  // The whole reply replaces its pieces, so pieces from a run that was cut off can't stay behind.
  const dropPieces = () => {
    while (s.items.at(-1)?.live && s.items.at(-1).kind !== "tool") s.next = Number(s.items.pop().key)
  }
  if (e.kind === "user") {
    s.said.set(s.lines, add({ kind: "user", text: e.text, by: e.by ?? NOBODY }))
    s.busy = true
  } else if (e.kind === "entry") {
    add({ kind: "entry", entry: e.entry, text: e.text ?? "", by: e.by ?? NOBODY, data: e.data ?? null })
    if (e.text) s.busy = true
  } else if (e.kind === "given") {
    const item = s.said.get(e.seen)
    if (item) changed[`item/${item.key}`] = Object.assign(item, { given: e.text })
  } else if (e.kind === "delta") {
    more("reply")
  } else if (e.kind === "thinking") {
    more("thinking")
  } else if (e.kind === "assistant") {
    dropPieces()
    for (const b of e.blocks ?? []) {
      if (b.kind === "text" && b.text.trim()) add({ kind: "reply", text: b.text })
      if (b.kind === "thinking" && b.text.trim()) add({ kind: "thinking", text: b.text })
      if (b.kind === "call") s.calls.set(b.id, add({ kind: "tool", tool: b.name, call: b.id, input: JSON.parse(b.input), live: true }))
    }
  } else if (e.kind === "model") {
    s.model = e.model
    s.level = e.text
  } else if (e.kind === "shortening") {
    add({ kind: "note", text: "Shortening the conversation for the model…", live: true })
  } else if (e.kind === "summary") {
    dropPieces()
    add({ kind: "summary", text: e.text })
  } else if (e.kind === "retry" || e.kind === "resumed") {
    dropPieces()
    s.busy = true
    add({ kind: "note", text: e.text || "The agent was cut off and goes on from here" })
  } else if (e.kind === "waiting" || e.kind === "call") {
    const item = s.calls.get(e.call_id)
    const waits = e.kind === "waiting" ? [e.text, e.waits.until && `until ${clock(e.waits.until)}`].filter(Boolean).join(", ") || "for something to happen" : ""
    const person = Boolean(waits && e.waits.person)
    if (!item || ((item.waits ?? "") === waits && Boolean(item.person) === person)) return
    changed[`item/${item.key}`] = Object.assign(item, { waits, person })
  } else if (e.kind === "result") {
    const item = s.calls.get(e.call_id)
    if (!item) return
    Object.assign(item, { live: false, waits: "", text: e.text ?? "", data: e.data ?? null, failed: e.failed, images: e.images ?? [] })
    changed[`item/${item.key}`] = item
  } else if (e.kind === "error" || e.kind === "stopped") {
    s.busy = false
    for (const item of s.items) {
      if (!item.live) continue
      item.live = false
      item.waits = ""
      if (item.kind === "tool") Object.assign(item, { failed: true, text: "Stopped" })
      changed[`item/${item.key}`] = item
    }
    add({ kind: e.kind === "error" ? "error" : "note", text: e.text || "Stopped" })
  } else if (e.kind === "done") {
    s.busy = false
  }
}

// One read at a time. A change that comes in during a read starts another one after it.
async function read(s) {
  s.again = true
  if (s.reading) return
  s.reading = true
  while (s.again) {
    s.again = false
    const res = await fetch(`/api/sessions/${s.conversation}/log/${s.at}`).catch(() => null)
    if (!res?.ok) break
    const bytes = new Uint8Array(await res.arrayBuffer())
    if (s !== current) break
    const end = bytes.lastIndexOf(10) + 1 // leaves a half-written line for the next read
    s.at += end
    const changed = {}
    const before = JSON.stringify([publicPart(s), s.items.map((i) => i.key + i.kind)])
    for (const line of new TextDecoder().decode(bytes.subarray(0, end)).split("\n")) if (line) {
      take(s, JSON.parse(line), changed)
      s.lines++
    }
    if (JSON.stringify([publicPart(s), s.items.map((i) => i.key + i.kind)]) !== before) Object.assign(changed, view())
    page.setData(changed)
    reveal()
  }
  s.reading = false
}

const view = () => ({ session: publicPart(current), items: current?.items.map(({ key, kind, tool, entry }) => ({ key, kind, tool, entry })) ?? [] })

// Reads what `roam/address.blood` writes: PLACE, /t/THING or /m/MESSAGE in it, and after -/ the view with its own part.
function placeNow() {
  const words = (text) => text.split("/").map((one) => { try { return decodeURIComponent(one) } catch { return one } })
  const hash = `/${location.hash.slice(1)}`
  const cut = hash.indexOf("/-/")
  const where = (cut < 0 ? hash : hash.slice(0, cut)).slice(1)
  const shown = cut < 0 ? "" : hash.slice(cut + 3)
  const [first, ...rest] = words(where)
  const [view, ...what] = words(shown)
  const at = first === "project" ? `project/${rest.shift() ?? ""}` : first
  const named = (sign) => (rest[0] === sign ? (rest[1] ?? "") : "")
  // "SESSION" is its first conversation, and "SESSION.2" another one.
  const [id, number = "1"] = at.split(".")
  const known = sessions.find((s) => s.id === id)
  const kind = !at ? (view && "view") : first === "project" ? "project" : known && (number === "1" || known.others.some((c) => c.id === at)) ? "session" : ""
  return { kind, ...(kind ? { at, thing: named("t"), message: named("m"), view, what: what.join("/") } : { at: "", thing: "", message: "", view: "", what: "" }) }
}

let wanted = "" // the message that the address names, until it was shown

function show() {
  const place = placeNow()
  const [id, number = "1"] = place.at.split(".")
  const known = place.kind === "session" ? sessions.find((s) => s.id === id) : null
  const conversation = known ? `${id}.${number}` : undefined
  if (current?.conversation !== conversation) {
    page.forget("item/")
    page.forgetPlaces() // the same path can be on another computer
    current = known ? { ...known, conversation, at: 0, next: 1, items: [], calls: new Map(), lines: 0, said: new Map(), model: "", level: "", busy: false } : null
    // A server side can answer something else for another session.
    for (const name of page.names("")) if (/^[^/]+\/[^/]+$/.test(name) && !/^(item|access)\//.test(name)) load(name)
  } else if (current) Object.assign(current, known)
  document.title = known?.others.find((c) => c.id === conversation)?.title ?? known?.title ?? "Roam"
  page.setData({ place, sessions, ...view() })
  page.tidy()
  // Before the sessions are there, nobody knows what the address means.
  if (place.kind && location.hash !== shownHash) {
    wanted = place.message
    shownHash = location.hash
  }
  reveal()
  seen()
  if (current) read(current)
}

let shownHash = ""
// The page scrolls to the message that the address names, once the log is read that far.
function reveal() {
  const item = wanted && current?.items.find((i) => i.id === wanted)
  if (!item) return
  wanted = ""
  page.reveal(item.key)
}

// The answer on the screen is one the person has seen. It is told once, and the list then comes again without its mark.
function seen() {
  const s = current
  // A session's news are those of its first conversation.
  if (!s || s.conversation !== `${s.id}.1` || document.visibilityState !== "visible" || s.answered <= s.read) return
  s.read = s.answered
  post(`/api/sessions/${s.id}/read`, { at: s.answered }).catch(() => {})
}
document.addEventListener("visibilitychange", seen)

// ---- Data that is only fetched when a part reads it

async function load(name) {
  if (name === "now") {
    const tick = () => page.setData({ now: { ms: Date.now(), offset: -new Date().getTimezoneOffset() } })
    setInterval(tick, 1000)
    return setTimeout(tick)
  }
  if (name === "minute") {
    const tick = () => page.setData({ minute: Date.now() })
    setInterval(tick, 60_000)
    return setTimeout(tick)
  }
  if (name === "providers") return loadProviders()
  if (name === "me") return loadMe()
  if (name.startsWith("access/")) {
    const got = await ask("/api/people/shared", { at: name.slice(7) })
    return page.setData({ [name]: got.ok ? got.answer : { problem: got.value } })
  }
  if (name === "sign-in") return setTimeout(() => page.setData({ "sign-in": signIn }))
  if (name === "problem") return
  const [plugin, method, ...rest] = name.split("/")
  if (!method || method.startsWith("..") || plugin === "item") return
  // One question at a time, so an older answer can't come last. A change meanwhile asks once more after it.
  const now = asking.get(name)
  if (now) {
    now.again = true
    return now.done
  }
  const one = { again: false }
  asking.set(name, one)
  one.done = fetchData(name, plugin, method, rest, one)
  return one.done
}
async function fetchData(name, plugin, method, rest, one) {
  do {
    one.again = false
    // What follows the method is its argument, as one text. The plugin's name can have the version it was made for.
    const got = await ask(`/api/ask/${plugin}/${method}`, rest.length ? rest.join("/") : undefined)
    if (got.answer?.final) finals.add(name)
    // A part that asked for one thing, such as a folder, says itself what is wrong with it.
    // Someone whose role is too low simply has no such data.
    page.setData(got.ok || got.refused ? { [name]: got.answer ?? null } : rest.length ? { [name]: { problem: got.value } } : { problem: `${name}: ${got.value}` })
  } while (one.again)
  asking.delete(name)
}
const asking = new Map() // data being asked for -> whether to ask again, and when it is there
const finals = new Set() // data that said it never changes

async function loadProviders() {
  const res = await fetch("/api/models").catch(() => null)
  if (!res?.ok) return failed(res)
  page.setData({ providers: await res.json() })
  return { ok: true, answer: null }
}

async function loadMe() {
  const res = await post("/api/people/me").catch(() => null)
  if (res?.status === 401) return location.reload() // signed out, here or from another browser
  if (res?.ok) page.setData({ me: { ...(await res.json()), origin: location.origin } })
}

async function refresh() {
  sessions = await get("/api/sessions", sessions)
  show()
}

// ---- What parts can ask for, as "roam/NAME"

const setSignIn = (now) => page.setData({ "sign-in": (signIn = { step: "", url: "", problem: "", ...now }) })

async function changeKeys(path, body) {
  const done = await ask(path, body)
  return done.ok ? loadProviders() : done
}

const ACTIONS = {
  // When the connection breaks nobody knows whether it arrived, so it is sent again with the same key, which counts once.
  async say({ conversation, text }) {
    const key = [...crypto.getRandomValues(new Uint32Array(3))].join("-")
    for (let wait = 500; ; wait *= 2) {
      const done = await ask(`/api/sessions/${conversation}/say`, { text, key })
      if (done.ok || !done.lost || wait > 4000) return done
      await new Promise((go) => setTimeout(go, wait))
    }
  },
  people: ({ what, ...rest }) => ask(`/api/people/${what}`, rest),
  stop: ({ conversation }) => ask(`/api/sessions/${conversation}/stop`),
  choose: ({ conversation, model, level }) => ask(`/api/sessions/${conversation}/model`, { model, level }),
  async new({ cwd, project, on }) {
    const made = await ask("/api/sessions", { cwd: cwd ?? "", project: project ?? "", on: on ?? "" })
    if (!made.ok) return made
    await refresh()
    location.hash = made.answer.id
    return made
  },
  part: ({ part, name, value }) => (page.tell(part, { name, value: value ?? "" }) ? undefined : { ok: false, value: `${part} is not on the page` }),
  go: ({ to }) => void (location.hash = to.replace(/^#/, "")),
  copy: ({ text }) => navigator.clipboard.writeText(text),
  paste: async () => ({ ok: true, answer: await navigator.clipboard.readText() }),
  key: ({ provider, key }) => changeKeys("/api/keys", { provider, key }),
  providers: loadProviders,
  // The secret half of a sign-in waits in this tab until the person is back.
  async "sign-in"({ provider }) {
    setSignIn({})
    const started = await ask("/api/sign-in", { provider, back: `${location.origin}/signed-in` })
    if (!started.ok) return started
    sessionStorage.setItem("sign-in", JSON.stringify({ provider, sign_in: started.answer }))
    if (provider === "openrouter") location.assign(started.answer.url)
    else setSignIn({ step: "paste", url: started.answer.url })
    return started
  },
  async "signed-in"({ address }) {
    const started = JSON.parse(sessionStorage.getItem("sign-in"))
    if (!started) return { ok: false, value: "That sign-in was started in another tab. Start again." }
    const done = await changeKeys("/api/signed-in", { ...started, address })
    if (done.ok) {
      sessionStorage.removeItem("sign-in")
      setSignIn({})
    }
    return done
  },
  "forget-sign-in": () => setSignIn({}),
  "forget-problem": () => page.setData({ problem: "" }),
}

// The texts an action can't do without.
const NEEDS = { part: ["part", "name"], people: ["what"], say: ["conversation", "text"], stop: ["conversation"], choose: ["conversation", "model", "level"], go: ["to"], copy: ["text"], key: ["provider", "key"], "sign-in": ["provider"], "signed-in": ["address"] }

async function call(to, args) {
  const [plugin, name] = to.split("/")
  const missing = plugin === "roam" ? (NEEDS[name] ?? []).filter((one) => typeof args?.[one] !== "string") : []
  if (missing.length) return { ok: false, value: `${to} needs ${missing.join(" and ")} in its args` }
  let done
  try {
    done = plugin === "roam" ? ((await (ACTIONS[name] ?? (() => ({ ok: false, value: `there is no ${to}` })))(args ?? {})) ?? { ok: true, answer: null }) : await ask(`/api/ask/${plugin}/${name}`, args)
  } catch (error) {
    done = { ok: false, value: String(error.message ?? error) }
  }
  return done
}

// ---- Plugins. Each one is swapped by itself, only when its version changed.

let loading = Promise.resolve()
async function loadPlugins() {
  const list = await get(safe ? "/api/page/built-in" : "/api/page", null)
  if (!list) return
  const gone = [...versions.keys()].filter((name) => !list.some((p) => p.name === name))
  for (const name of gone) {
    versions.delete(name)
    page.remove(name)
  }
  const next = await Promise.all(
    list
      .filter(({ name, version }) => versions.get(name) !== version)
      .map(async ({ name, version }) => {
        const code = await fetch(`/code/${name}/${version}`).catch(() => null)
        return code?.ok ? { name, version, bytes: await code.arrayBuffer() } : null
      }),
  )
  const got = next.filter(Boolean)
  for (const { name, version } of got) versions.set(name, version)
  if (got.length || gone.length) await page.swap(got)
  for (const { name, version } of got) {
    const loaded = Promise.all(page.names("").filter((one) => one.split(/[@/]/)[0] === name && one.includes("/")).map(load))
    // Tells the agent what its change looks like, because it can't see the page. Not before its data is there, which nothing else waits for.
    if (/^\d/.test(version)) loaded.then(() => post("/api/drawn", { plugin: name, version, parts: page.drawn(name) })).catch(() => {})
  }
}
const pluginsChanged = () => (loading = loading.then(loadPlugins))

onhashchange = show
if (location.hash.startsWith("#signed-in?")) {
  const address = location.href.replace("#signed-in", "")
  history.replaceState(null, "", "/") // the code works once, but it needn't stay in the address bar
  signIn = { step: "back", url: "", problem: "" }
  ACTIONS["signed-in"]({ address }).then((done) => setSignIn({ step: "back", problem: done.ok ? "" : done.value }))
}
const changes = new EventSource("/api/changes")
// Also runs after a lost connection, so nothing written meanwhile is missed.
let version = ""
const hidden = new Set()
changes.onopen = async () => {
  // Roam's own code can change too. What parts remember survives the reload.
  const now = await fetch("/api/version").then((res) => (res.ok ? res.text() : ""), () => "")
  if (version && now && now !== version) return location.reload()
  version ||= now
  today = Number(now.split("\n")[1]) || today
  refresh()
  pluginsChanged()
  for (const name of page.names("")) if (name.includes("/") || name === "me") load(name)
}
changes.onmessage = (event) => {
  const [id, number] = event.data.split(".")
  const known = sessions.find((s) => s.id === id)
  const listed = known && (number === "1" ? known.title !== "New session" : known.others.some((c) => c.id === event.data))
  // One that isn't in the list even after asking is in a session this person can't see.
  if (!listed && !hidden.has(id)) refresh().then(() => sessions.some((s) => s.id === id) || hidden.add(id))
  if (event.data === current?.conversation) read(current)
}
changes.addEventListener("people", () => {
  hidden.clear()
  refresh()
  for (const name of [...page.names("me"), ...page.names("access/")]) load(name)
})
changes.addEventListener("sessions", refresh)
changes.addEventListener("page", pluginsChanged)
changes.addEventListener("data", (event) => {
  for (const name of page.names("")) if (name.split(/[@/]/)[0] === event.data && name.includes("/") && !finals.has(name)) load(name)
})
