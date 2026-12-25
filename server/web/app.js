// The page. It draws a session from its log and reads the new part whenever the server says the log grew.
const $ = (id) => document.getElementById(id)
const post = (path, body) => fetch(path, { method: "POST", headers: { "X-Roam": "1", "Content-Type": "application/json" }, body: JSON.stringify(body ?? {}) })

let current = null // the session on screen
let sessions = []
let apps = []

function add(kind, text) {
  const el = document.createElement("div")
  el.className = kind
  el.textContent = text
  $("log").append(el)
  return el
}

function addCall(s, c) {
  const box = document.createElement("details")
  const input = JSON.parse(c.input)
  const summary = document.createElement("summary")
  summary.textContent = `${c.name} ${input.command ?? input.path ?? ""}`.slice(0, 120)
  const output = document.createElement("pre")
  output.textContent = "Running…"
  box.append(summary, output)
  $("log").append(box)
  s.calls.set(c.id, { summary, output, running: true })
}

function addThinking(text) {
  const box = document.createElement("details")
  const summary = document.createElement("summary")
  summary.textContent = "Thinking"
  const words = document.createElement("div")
  words.className = "thinking"
  words.textContent = text
  box.append(summary, words)
  $("log").append(box)
  return box
}

function draw(s, e) {
  if (e.kind === "user") {
    add("user", e.text)
    s.busy = true
  } else if (e.kind === "delta") {
    s.reply ??= add("reply", "")
    s.reply.append(e.text)
  } else if (e.kind === "thinking") {
    s.thinking ??= addThinking("")
    s.thinking.lastChild.append(e.text)
  } else if (e.kind === "assistant") {
    // The whole reply replaces its pieces, so pieces from a run that was cut off can't stay behind.
    s.reply?.remove()
    s.thinking?.remove()
    s.reply = s.thinking = null
    for (const b of e.blocks ?? []) {
      if (b.kind === "text" && b.text.trim()) add("reply", b.text)
      if (b.kind === "thinking" && b.text.trim()) addThinking(b.text)
      if (b.kind === "call") addCall(s, b)
    }
  } else if (e.kind === "result") {
    const call = s.calls.get(e.call_id)
    if (!call) return
    call.running = false
    call.output.textContent = e.text || "(no output)"
    if (e.failed) call.summary.append(" · failed")
  } else if (e.kind === "error" || e.kind === "stopped") {
    s.reply = s.thinking = null
    s.busy = false
    add(e.kind === "error" ? "error" : "note", e.text || "Stopped")
    for (const call of s.calls.values()) if (call.running) call.output.textContent = "Stopped"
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
    const res = await fetch(`/api/sessions/${s.id}/log/${s.at}`).catch(() => null)
    if (!res?.ok) break
    const bytes = new Uint8Array(await res.arrayBuffer())
    if (s !== current) break
    const end = bytes.lastIndexOf(10) + 1 // leaves a half-written line for the next read
    s.at += end
    const log = $("log")
    const atEnd = log.scrollHeight - log.scrollTop - log.clientHeight < 80
    for (const line of new TextDecoder().decode(bytes.subarray(0, end)).split("\n")) if (line) draw(s, JSON.parse(line))
    if (atEnd) log.scrollTop = log.scrollHeight
    $("stop").hidden = !s.busy
  }
  s.reading = false
}

function links(items, address, name, now) {
  return items.map((item) => {
    const a = document.createElement("a")
    a.href = address(item)
    a.textContent = name(item)
    if (item === now) a.setAttribute("aria-current", "page")
    return a
  })
}

function show() {
  const id = location.hash.slice(1)
  const now = sessions.find((s) => s.id === id)
  const app = apps.find((a) => `app/${a.name}` === id)
  $("list").replaceChildren(...links(sessions, (s) => `#${s.id}`, (s) => s.title, now))
  $("apps").replaceChildren(...links(apps, (a) => `#app/${a.name}`, (a) => a.name, app))
  $("apps-title").hidden = !apps.length
  document.body.classList.toggle("open", !!(now || app))
  $("form").hidden = !now
  $("log").hidden = !!app
  $("app").hidden = !app
  // The version is part of the address, so a new build reloads the frame and nothing else does.
  const address = app ? `/p/${app.name}/${app.key}/?v=${app.live}` : "about:blank"
  if ($("app").getAttribute("src") !== address) $("app").setAttribute("src", address)
  $("app").title = app?.name ?? ""
  $("title").textContent = now?.title ?? app?.name ?? "Pick a session or make a new one"
  $("cwd").textContent = now?.cwd ?? ""
  if (current?.id === now?.id) return
  $("log").replaceChildren()
  $("stop").hidden = true
  current = now ? { id, at: 0, calls: new Map(), reply: null, thinking: null, busy: false } : null
  if (current) read(current)
}

async function load() {
  const get = async (path, old) => {
    const res = await fetch(path).catch(() => null)
    return res?.ok ? res.json() : old
  }
  ;[sessions, apps] = await Promise.all([get("/api/sessions", sessions), get("/api/plugins", apps)])
  show()
}

$("form").onsubmit = async (event) => {
  event.preventDefault()
  const text = $("text").value
  if (!current || !text.trim()) return
  $("text").value = ""
  const res = await post(`/api/sessions/${current.id}/say`, { text }).catch(() => null)
  if (res?.ok) return
  $("text").value = text // keeps what they wrote
  add("error", `Not sent: ${(await res?.text()) || "the server can't be reached"}`)
}
$("text").onkeydown = (event) => {
  if (event.key !== "Enter" || event.shiftKey || event.isComposing) return
  event.preventDefault()
  $("form").requestSubmit()
}
$("stop").onclick = () => post(`/api/sessions/${current.id}/stop`)
$("back").onclick = () => (location.hash = "")
$("new").onclick = () => {
  $("problem").textContent = ""
  $("make").showModal()
}
$("cancel").onclick = () => $("make").close()
$("make").firstElementChild.onsubmit = async (event) => {
  event.preventDefault()
  const res = await post("/api/sessions", { cwd: $("folder").value.trim() }).catch(() => null)
  if (!res?.ok) {
    $("problem").textContent = (await res?.text()) || "The server can't be reached"
    return
  }
  const made = await res.json()
  $("make").close()
  await load()
  location.hash = made.id
}

onhashchange = show
const changes = new EventSource("/api/changes")
// Also runs after a lost connection, so nothing written meanwhile is missed.
changes.onopen = async () => {
  await load()
  if (current) read(current)
}
changes.onmessage = (event) => {
  const known = sessions.find((s) => s.id === event.data)
  if (!known || known.title === "New session") load()
  if (event.data === current?.id) read(current)
}
changes.addEventListener("plugin", load)
