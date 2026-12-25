// The page. It draws a session from its log and reads the new part whenever the server says the log grew.
const $ = (id) => document.getElementById(id)
const post = (path, body) => fetch(path, { method: "POST", headers: { "X-Roam": "1", "Content-Type": "application/json" }, body: JSON.stringify(body ?? {}) })

let current = null // the session on screen
let sessions = []
let apps = []
let providers = [] // each with its models, when there is a key for it

function add(kind, text) {
  const el = document.createElement("div")
  el.className = kind
  el.textContent = text
  $("log").append(el)
  return el
}

const LABELS = {
  models: (input) => `List ${input.type ?? ""} models`,
  classify: (input) => `Classify with ${input.model}`,
  generate_images: (input) => `Generate images with ${input.model}`,
}

function addCall(s, c) {
  const box = document.createElement("details")
  const input = JSON.parse(c.input)
  const summary = document.createElement("summary")
  summary.textContent = (LABELS[c.name]?.(input) ?? `${c.name} ${input.command ?? input.path ?? ""}`).slice(0, 120)
  const output = document.createElement("pre")
  output.textContent = "Running…"
  box.append(summary, output)
  $("log").append(box)
  s.calls.set(c.id, { box, summary, output, running: true })
}

// Pictures a tool made stand below its line, and ones the agent only looked at are inside it.
function addPictures(s, call, e) {
  const row = document.createElement("div")
  row.className = "pictures"
  for (const name of e.images) {
    const link = document.createElement("a")
    link.href = `/api/sessions/${s.id}/images/${name}`
    link.target = "_blank"
    const img = document.createElement("img")
    img.alt = e.tool === "read" ? "Picture the agent looked at" : "Picture the agent made"
    img.src = link.href
    // A picture gets its height late, so the end of the chat has to be kept in view again.
    img.onload = () => {
      const log = $("log")
      if (log.scrollHeight - log.scrollTop - log.clientHeight < 80 + img.offsetHeight) log.scrollTop = log.scrollHeight
    }
    link.append(img)
    row.append(link)
  }
  if (e.tool === "read") call.box.append(row)
  else call.box.after(row)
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
  } else if (e.kind === "model") {
    s.model = { model: e.model, level: e.text }
    showModel()
  } else if (e.kind === "retry") {
    s.reply?.remove()
    s.thinking?.remove()
    s.reply = s.thinking = null
    add("note", e.text)
  } else if (e.kind === "result") {
    const call = s.calls.get(e.call_id)
    if (!call) return
    call.running = false
    call.output.textContent = e.text || "(no output)"
    if (e.failed) call.summary.append(" · failed")
    if (e.images) addPictures(s, call, e)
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
  $("stop").hidden = $("open-models").hidden = true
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

const nameOf = (id) => providers.flatMap((p) => p.models.map((m) => [`${p.id}/${m.id}`, m.name])).find(([full]) => full === id)?.[1] ?? id

function showModel() {
  const now = current?.model
  $("open-models").hidden = !now
  if (now) $("open-models").textContent = now.level === "off" ? nameOf(now.model) : `${nameOf(now.model)} · ${now.level}`
}

async function loadProviders() {
  const res = await fetch("/api/models").catch(() => null)
  if (!res?.ok) return (await res?.text()) || "The server can't be reached"
  providers = await res.json()
  showModel()
  return ""
}

function drawModels() {
  const now = current.model
  const words = $("find").value.toLowerCase().split(/\s+/)
  const all = providers.flatMap((p) => p.models.map((m) => ({ ...m, provider: p.id, full: `${p.id}/${m.id}` })))
  const found = all.filter((m) => words.every((w) => `${m.full} ${m.name}`.toLowerCase().includes(w)))
  $("choices").replaceChildren(
    ...found.slice(0, 100).map((m) => {
      const button = document.createElement("button")
      const about = document.createElement("small")
      about.textContent = `${m.provider} · $${m.input} in, $${m.output} out per million tokens`
      button.append(m.name, about)
      button.setAttribute("aria-pressed", m.full === now.model)
      button.onclick = () => choose(m.full, m.levels.includes(now.level) ? now.level : m.levels.includes("low") ? "low" : m.levels[0])
      return button
    }),
  )
  if (found.length > 100) $("choices").append(note(`${found.length - 100} more. Type to narrow it down.`))
  if (!found.length) $("choices").append(note(all.length ? "No model has that name." : "There are no keys yet. Add one with the Keys button."))
  const levels = all.find((m) => m.full === now.model)?.levels ?? [now.level]
  $("level").replaceChildren(...levels.map((l) => new Option(l, l, false, l === now.level)))
}

function note(text) {
  const p = document.createElement("p")
  p.className = "note"
  p.textContent = text
  return p
}

async function choose(model, level) {
  const s = current
  const res = await post(`/api/sessions/${s.id}/model`, { model, level }).catch(() => null)
  if (!res?.ok) return $("choices").prepend(note("Not changed: the server can't be reached"))
  s.model = { model, level }
  showModel()
  drawModels()
}

function drawKeys() {
  $("have").replaceChildren(
    ...providers.filter((p) => p.key !== "none").map((p) => {
      const li = document.createElement("li")
      const where = document.createElement("small")
      where.textContent = p.key === "saved" ? "saved here" : "from the environment"
      li.append(p.id, where)
      if (p.key === "saved") {
        const remove = document.createElement("button")
        remove.textContent = "Remove"
        remove.setAttribute("aria-label", `Remove the key for ${p.id}`)
        remove.onclick = () => changeKeys("/api/keys", { provider: p.id, key: "" })
        li.append(remove)
      }
      return li
    }),
  )
  const picked = $("provider").value
  $("provider").replaceChildren(new Option("Pick one", ""), ...providers.map((p) => new Option(p.id, p.id, false, p.id === picked)))
}

// Sends something about keys, then shows what there is now. Answers whether it worked.
async function changeKeys(path, body) {
  $("keys-problem").textContent = ""
  const res = await post(path, body).catch(() => null)
  $("keys-problem").textContent = res?.ok ? await loadProviders() : (await res?.text()) || "The server can't be reached"
  drawKeys()
  return !!res?.ok
}

async function openKeys() {
  $("paste").hidden = true
  $("keys-problem").textContent = ""
  if (!$("keys").open) $("keys").showModal()
  drawKeys()
  $("keys-problem").textContent = await loadProviders()
  drawKeys()
}

$("open-keys").onclick = openKeys
$("open-models").onclick = async () => {
  $("find").value = ""
  $("models").showModal()
  drawModels()
  await loadProviders()
  if (current) drawModels()
}
$("find").oninput = drawModels
$("level").onchange = () => choose(current.model.model, $("level").value)
for (const button of document.querySelectorAll("[data-close]")) button.onclick = () => button.closest("dialog").close()
$("add-key").onsubmit = async (event) => {
  event.preventDefault()
  if (await changeKeys("/api/keys", { provider: $("provider").value, key: $("key").value })) $("key").value = ""
}

// The secret half of a sign-in waits in this tab until the person is back.
for (const button of document.querySelectorAll("[data-sign-in]")) {
  button.onclick = async () => {
    const provider = button.dataset.signIn
    $("keys-problem").textContent = ""
    const res = await post("/api/sign-in", { provider, back: `${location.origin}/signed-in` }).catch(() => null)
    if (!res?.ok) return ($("keys-problem").textContent = (await res?.text()) || "The server can't be reached")
    const started = await res.json()
    sessionStorage.setItem("sign-in", JSON.stringify({ provider, sign_in: started }))
    if (provider === "openrouter") return location.assign(started.url)
    $("go").href = started.url
    $("paste").hidden = false
    $("address").value = ""
    $("address").scrollIntoView()
  }
}
async function finishSignIn(address) {
  const started = JSON.parse(sessionStorage.getItem("sign-in"))
  if (!started) return ($("keys-problem").textContent = "That sign-in was started in another tab. Start again.")
  if (!(await changeKeys("/api/signed-in", { ...started, address }))) return
  sessionStorage.removeItem("sign-in")
  $("paste").hidden = true
}
$("paste").onsubmit = (event) => {
  event.preventDefault()
  finishSignIn($("address").value)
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
loadProviders()
if (location.hash.startsWith("#signed-in?")) {
  const address = location.href.replace("#signed-in", "")
  history.replaceState(null, "", "/") // the code works once, but it needn't stay in the address bar
  openKeys().then(() => finishSignIn(address))
}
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
