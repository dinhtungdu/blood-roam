import { createPage, same } from "./core.js"

// The page's data and actions. It draws nothing: the plugins do, from this data. `roam/data.blood` describes it.
// Says which conversation it is about, because someone can have a role in only that session: the one that the request names, or the one on screen.
let leaving = false // what is asked while the page goes away still has to arrive
const post = (path, body) => fetch(path, { method: "POST", keepalive: leaving, headers: { "X-Roam": "1", "X-Roam-At": (typeof body?.at === "string" && body.at) || (current?.conversation ?? "roam"), "Content-Type": "application/json" }, body: JSON.stringify(body ?? {}) })

// The page begins in the colors it was left in, light or dark, before any plugin can say which.
const colors = document.querySelector("meta[name=color-scheme]")
colors.content = localStorage.getItem("colors") || colors.content
addEventListener("pagehide", () => {
  const now = getComputedStyle(document.documentElement).colorScheme
  if (now !== "normal") localStorage.setItem("colors", now)
})

const safe = location.pathname === "/safe" // shows only the built-in plugins
// What the server put in the page itself, so that it can draw before it asked for anything. `server/page.blood` has what it is.
const beginning = JSON.parse(document.getElementById("beginning")?.textContent ?? "null")
let whole = false // whether `sessions` are all there are, or only the newest
let sessions = []
let projects = null // the ones the person sees, so that an address of one is known as such
let archived = []
// One in the archive can still be read, as from a message that was found.
const chatOf = (id) => sessions.find((s) => s.id === id) ?? archived.find((s) => s.id === id)
let current = null // the session on screen, with the log of one of its conversations as far as it has been read
const beside = new Map() // the same for other conversations that a part shows next to it, by their ids
let signIn = { step: "", url: "", problem: "" }

// 503: the plugin that was asked isn't up, or went down before it answered.
const failed = async (res) => ({ ok: false, lost: !res, away: !res || res.status === 503, refused: res?.status === 403, value: (await res?.text()) || "The server can't be reached" })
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

function stored(where, name, none) {
  try {
    return JSON.parse(where.getItem(name)) ?? none
  } catch {
    return none
  }
}

// Sends a file that someone attaches. `sent(share)` tells how much of it is there, from 0 to 1. Answers what the server calls it, or why it isn't there.
function upload(file, sent) {
  return new Promise((done) => {
    const send = new XMLHttpRequest()
    send.open("POST", `/api/uploads/${encodeURIComponent(file.name || "file")}`)
    send.setRequestHeader("X-Roam", "1")
    send.setRequestHeader("X-Roam-At", current?.conversation ?? (placeNow().at || "roam"))
    send.upload.onprogress = (event) => event.total && sent(event.loaded / event.total)
    send.onload = () => done(send.status === 201 ? JSON.parse(send.responseText) : { problem: send.status === 413 ? TOO_LARGE : send.responseText || "It could not be sent" })
    send.onerror = () => done({ problem: file.size > MOST_UPLOAD ? TOO_LARGE : "The server can't be reached" })
    send.send(file)
  })
}
const MOST_UPLOAD = 26_214_400
const TOO_LARGE = "Larger than 25 MB"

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
  // What parts remember, such as a half-written message, survives a reload of the page. How the person set something up is kept in this browser for good.
  saved: safe ? [] : [...stored(sessionStorage, "states", []), ...stored(localStorage, "kept", [])],
  atEnd: () => seen(),
  upload,
})
addEventListener("pageshow", () => (leaving = false))
addEventListener("pagehide", () => {
  leaving = true
  page.leave()
  if (safe) return
  localStorage.setItem("kept", JSON.stringify(page.kept()))
  sessionStorage.setItem("states", JSON.stringify(page.states()))
})

// ---- The session on screen

function publicPart(s) {
  if (!s) return s
  // Another conversation than the first can work elsewhere. What is new in a session is what its first one said.
  const own = s.others.find((c) => c.id === s.conversation)
  const work = own?.cwd ? own : s
  return { id: s.id, title: s.title, cwd: work.cwd, created: s.created, conversation: s.conversation, earlier: s.from > 0, later: s.more, others: s.others, model: s.model, level: s.level, busy: s.busy, at: s.at, role: s.role, on: work.on, state: s.state, touched: s.touched, answered: own ? 0 : s.answered, read: own ? 0 : s.read, archived: s.archived }
}
// A part of the log is read at a time: `from` and `first` are the byte and the line that it begins with here, `upTo` the byte it was read to, and `more` says that the log goes on there.
// `free` are the keys of pieces that the whole of them takes over.
const opened = (known, conversation) => ({ ...known, conversation, from: 0, first: 0, upTo: -1, more: false, free: [], items: [], waiting: [], given: 0, back: [], calls: new Map(), lines: 0, last: 0, said: new Map(), model: "", level: "", busy: false, around: undefined, before: null, shown: null, reading: false, again: false, fetching: false, goesOn: false })
// The page's data of a conversation. One beside the one on screen has its id in front of each name.
const named = (s, data) => (s === current ? data : Object.fromEntries(Object.entries(data).map(([name, value]) => [`${s.conversation}|${name}`, value])))

// A time on the person's own clock, with the day when it isn't today.
function clock(ms) {
  const at = new Date(ms)
  const time = at.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })
  return at.toDateString() === new Date().toDateString() ? time : `${at.toLocaleDateString([], { day: "numeric", month: "short" })}, ${time}`
}

const NOBODY = { kind: "", id: "", name: "" }

// The longest end of a command's output that shows while it runs.
const MOST_OUTPUT = 4000

// The agent was given all before an event. Messages from before that are read, and those that came while it worked now stand where it read them.
function readTo(s, seen, changed) {
  if (seen <= s.given) return
  s.given = seen
  for (const item of s.waiting.filter((i) => i.queued === "next" && Number(i.id) < seen)) {
    s.waiting.splice(s.waiting.indexOf(item), 1)
    Object.assign(item, { queued: "", key: item.id })
    s.items.push((changed[`item/${item.key}`] = item))
  }
}

// Takes a message off the chat, because its sender took it back or a stop did.
function without(s, id) {
  for (const list of [s.waiting, s.items]) {
    const at = list.findIndex((i) => i.kind === "user" && i.id === id)
    if (at >= 0) return list.splice(at, 1)[0]
  }
}

// Puts one event of the log into the session's items. `changed` collects the data that must be drawn again.
function take(s, e, changed) {
  let nth = 0
  const add = (item) => {
    // By the line of its event, so it is the same wherever the reading began.
    const key = s.free.shift() ?? (nth ? `${s.lines}-${nth}` : String(s.lines))
    nth++
    s.items.push((changed[`item/${key}`] = { key, id: String(s.lines), at: e.at ?? 0, from: s.last, session: s.id, conversation: s.conversation, ...item }))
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
    while (s.items.at(-1)?.live && s.items.at(-1).kind !== "tool") s.free.unshift(s.items.pop().key)
  }
  if (e.kind === "user" || e.kind === "queued") {
    const text = e.text ?? ""
    const said = { kind: "user", text, by: e.by ?? NOBODY, files: e.files ?? [], mentions: e.mentions ?? [], failed: e.by?.kind === "subagent" && text.startsWith("It failed") }
    // Its turn came, so it stands at the end of what was done meanwhile.
    s.shortens = false
    if (e.kind === "user" && e.seen) without(s, String(e.seen))
    // What a person says to an agent at work waits below all that goes on, until it is read.
    if (e.kind === "queued" || (s.busy && e.by?.kind === "person")) {
      const key = `w${s.lines}`
      const item = { key, id: String(s.lines), at: e.at ?? 0, from: s.last, session: s.id, conversation: s.conversation, ...said, queued: e.kind === "queued" ? "later" : "next" }
      s.waiting.push((changed[`item/${key}`] = item))
      s.said.set(s.lines, item)
    } else s.said.set(s.lines, add(said))
    s.busy = true
  } else if (e.kind === "asking") {
    readTo(s, e.seen, changed)
  } else if (e.kind === "taken") {
    without(s, String(e.seen))
    s.back = s.back.filter((one) => one.id !== String(e.seen))
  } else if (e.kind === "output") {
    const item = s.calls.get(e.call_id)
    if (item) changed[`item/${item.key}`] = Object.assign(item, { text: ((item.text ?? "") + e.text).slice(-MOST_OUTPUT) })
  } else if (e.kind === "entry") {
    add({ kind: "entry", entry: e.entry, text: e.text ?? "", by: e.by ?? NOBODY, data: e.data ?? null })
    if (e.text) s.busy = true
  } else if (e.kind === "given") {
    const item = s.said.get(e.seen)
    // It also says what the agent read of the files and names, and then the words are the same.
    if (item && e.text !== item.text) changed[`item/${item.key}`] = Object.assign(item, { given: e.text })
  } else if (e.kind === "delta") {
    more("reply")
  } else if (e.kind === "thinking") {
    more("thinking")
  } else if (e.kind === "assistant") {
    dropPieces()
    readTo(s, e.seen, changed)
    // A reply that calls something is a word on the way, and only the last one is the answer.
    const final = !(e.blocks ?? []).some((b) => b.kind === "call")
    for (const b of e.blocks ?? []) {
      if (b.kind === "text" && b.text.trim()) add({ kind: "reply", text: b.text, final })
      if (b.kind === "thinking" && b.text.trim()) add({ kind: "thinking", text: b.text })
      if (b.kind === "call") s.calls.set(b.id, add({ kind: "tool", tool: b.name, call: b.id, input: JSON.parse(b.input), live: true }))
    }
  } else if (e.kind === "model") {
    s.model = e.model
    s.level = e.text
  } else if (e.kind === "fresh") {
    add({ kind: "fresh", text: e.text, by: e.by ?? NOBODY })
    s.busy = true
    s.shortens = false
  } else if (e.kind === "shorten") {
    // Someone asked for it. While the agent rests this is all it does.
    s.shortens = !s.busy
    s.busy = true
  } else if (e.kind === "kept") {
    dropPieces()
    add({ kind: "note", text: `Not shortened: ${e.text}` })
    if (s.shortens) s.busy = s.shortens = false
  } else if (e.kind === "shortening") {
    add({ kind: "note", text: "Shortening the conversation for the model…", live: true })
  } else if (e.kind === "summary") {
    dropPieces()
    add({ kind: "summary", text: e.text })
    if (s.shortens) s.busy = s.shortens = false
  } else if (e.kind === "retry" || e.kind === "resumed") {
    dropPieces()
    s.busy = true
    add({ kind: "note", text: e.text || "The agent was cut off and goes on from here" })
  } else if (e.kind === "waiting" || e.kind === "call") {
    // A call that a script made comes with its first event.
    const own = e.of && e.blocks?.[0]
    if (own) s.calls.set(own.id, add({ kind: "tool", tool: own.name, call: own.id, of: e.of, input: JSON.parse(own.input), live: true }))
    const item = s.calls.get(e.call_id)
    const waits = e.kind === "waiting" ? [e.text, e.waits.until && `until ${clock(e.waits.until)}`].filter(Boolean).join(", ") || "for something to happen" : ""
    const person = Boolean(waits && e.waits.person)
    const ask = (waits && e.waits.ask) || null
    if (!item || ((item.waits ?? "") === waits && Boolean(item.person) === person && !ask)) return
    // An answered question stays with its call.
    changed[`item/${item.key}`] = Object.assign(item, { waits, person }, ask && { ask, answered: "", answerer: NOBODY })
  } else if (e.kind === "signal") {
    const item = s.calls.get(e.call_id)
    if (!item?.ask || !e.by) return
    const same = item.ask.answers.find((one) => JSON.stringify(one.value ?? one.label) === e.text)
    changed[`item/${item.key}`] = Object.assign(item, { answered: same?.label ?? (e.text === "null" ? "Declined" : typeof JSON.parse(e.text) === "object" ? "Added" : String(JSON.parse(e.text))), answerer: e.by, person: false })
  } else if (e.kind === "result") {
    const item = s.calls.get(e.call_id)
    if (!item) return
    Object.assign(item, { live: false, waits: "", person: false, ended: e.at ?? 0, text: e.text ?? "", data: e.data ?? null, failed: e.failed, images: e.images ?? [] })
    changed[`item/${item.key}`] = item
  } else if (e.kind === "error" || e.kind === "stopped") {
    s.busy = false
    for (const item of s.items) {
      if (!item.live) continue
      item.live = false
      item.waits = ""
      item.person = false
      item.ended = e.at ?? 0
      if (item.kind === "tool") Object.assign(item, { failed: e.kind === "error", text: [item.text, "Stopped"].filter(Boolean).join("\n") })
      changed[`item/${item.key}`] = item
    }
    // A stop gives people back what the agent hadn't read.
    if (e.kind === "stopped") for (const item of [...s.items, ...s.waiting].filter((i) => i.kind === "user" && Number(i.id) >= s.given && (i.queued || ["person", "agent"].includes(i.by.kind)))) {
      without(s, item.id)
      if (item.by.kind === "person") s.back.push(item)
    }
    add({ kind: e.kind === "error" ? "error" : "note", text: e.text || "Stopped" })
  } else if (e.kind === "done") {
    s.busy = false
  }
}

// Takes lines of the log in. Answers what has to be drawn again.
function takeLines(s, lines) {
  const changed = {}
  for (const line of lines) if (line) {
    const e = JSON.parse(line)
    if (e.skip) s.lines += e.skip
    else {
      take(s, e, changed)
      s.free = []
      s.lines++
      if (e.at) s.last = e.at
    }
  }
  return changed
}

// A part of a log, and how things stood where it begins.
async function part(s, which, at) {
  const res = await fetch(`/api/sessions/${s.conversation}/part/${which}/${at}`).catch(() => null)
  if (!res?.ok) return null
  const [first, ...lines] = (await res.text()).split("\n")
  return { ...JSON.parse(first), lines }
}
// Begins to read with a part.
const begins = (s, { from, line, last, model, level, busy }) => Object.assign(s, { from, first: line, lines: line, given: line, last, model, level, busy })
const isShown = (s) => s === current || s === beside.get(s.conversation)

// A plugin of before version 5 takes `items` for all there are, so for one the log is read from its start.
const readsAll = () => page.older("items", 5)

// One read at a time. A change that comes in during a read starts another one after it.
async function read(s) {
  s.again = true
  if (s.reading) return
  s.reading = true
  while (s.again) {
    s.again = false
    let changed
    if (s.upTo < 0 && !readsAll()) {
      const got = await part(s, s.around ? "around" : "end", s.around ?? 0)
      if (!got) break
      if (!isShown(s)) break
      begins(s, got)
      s.upTo = got.to
      s.more = got.more
      s.again ||= !got.more
      changed = takeLines(s, got.lines)
      if (s === current && s.from) s.before = part(s, "before", s.from)
    } else if (s.more) {
      if (!s.goesOn) break
      s.goesOn = false
      const got = await part(s, "after", s.upTo)
      if (!got || !isShown(s)) break
      s.upTo = got.to
      s.more = got.more
      s.again ||= !got.more
      changed = takeLines(s, got.lines)
    } else {
      const res = await fetch(`/api/sessions/${s.conversation}/log/${Math.max(s.upTo, 0)}`).catch(() => null)
      if (!res?.ok) break
      const bytes = new Uint8Array(await res.arrayBuffer())
      if (!isShown(s)) break
      const end = bytes.lastIndexOf(10) + 1 // leaves a half-written line for the next read
      s.upTo = Math.max(s.upTo, 0) + end
      changed = takeLines(s, new TextDecoder().decode(bytes.subarray(0, end)).split("\n"))
    }
    page.setData(named(s, { ...changed, ...view(s, changed) }))
    reveal()
  }
  s.reading = false
  giveBack(s)
}

// Puts what was said before in front of it. The part before that is asked for at once, so that it is there when someone goes on.
async function readEarlier(s) {
  if (s.fetching || !s.from) return
  s.fetching = true
  const got = await (s.before ?? part(s, "before", s.from))
  s.before = null
  s.fetching = false
  if (!got || !isShown(s) || got.to !== s.from) return
  const old = begins(opened(s, s.conversation), got)
  const changed = takeLines(old, got.lines)
  s.items = [...old.items, ...old.waiting, ...s.items]
  Object.assign(s, { from: got.from, first: got.line })
  if (s.from) s.before = part(s, "before", s.from)
  page.setData(named(s, { ...changed, ...view(s, changed) }))
}

// Reads the conversation anew: from its end, or around the event `at`.
function readAgain(s, at) {
  const again = { ...opened(s, s.conversation), around: at }
  if (s === current) current = again
  else beside.set(s.conversation, again)
  return read(again)
}

// What a stop gave back goes into the box of who wrote it, on whichever of their browsers is there first. The server lets only one have it.
const draftOf = (item) => JSON.stringify({ text: item.text, files: item.files, mentions: item.mentions })
let me = ""
async function giveBack(s) {
  const scope = s === current ? "" : s.conversation
  if (!me || document.visibilityState !== "visible" || !page.has(COMPOSER, scope)) return
  for (const item of s.back.filter((one) => one.by.id === me)) {
    s.back = s.back.filter((one) => one !== item)
    const done = await ask(`/api/sessions/${s.conversation}/take`, { message: item.id })
    if (done.ok) page.tell(COMPOSER, { name: "back", value: draftOf(item) }, scope)
  }
}
const COMPOSER = "composer/composer"

// What the chat needs to know of every item, to say which ones show and which stand together. It is told only when one of these changes.
const lineOf = ({ key, kind, tool, entry, call, of, by, at, from, ended, live, failed, final, person, ask, images, text, queued }) => ({
  key, kind, tool, entry, call, of, at, from, ended, live, failed, final, person,
  by: by?.kind, asks: Boolean(ask), pictures: Boolean(images?.length), tick: kind === "reply" && text.trim() === "✓", queued,
})
// Those of the items that didn't change are the same as before, and when all are, so is the list.
const lines = new WeakMap()
function view(s, changed = {}) {
  if (!s) return { session: s, items: [] }
  for (const [name, item] of Object.entries(changed)) if (name.startsWith("item/")) {
    const now = lineOf(item)
    if (!same(lines.get(item), now)) lines.set(item, now)
  }
  const all = [...s.items, ...s.waiting].map((item) => lines.get(item) ?? lines.set(item, lineOf(item)).get(item))
  if (all.length !== s.shown?.length || all.some((line, i) => line !== s.shown[i])) s.shown = all
  return { session: publicPart(s), items: s.shown }
}

// Reads what `roam/address.blood` writes: PLACE, /t/THING or /m/MESSAGE in it, and after -/ the view with its own part.
function placeNow() {
  const words = (text) => text.split("/").map((one) => { try { return decodeURIComponent(one) } catch { return one } })
  const hash = `/${location.hash.slice(1)}`
  const cut = hash.indexOf("/-/")
  const where = (cut < 0 ? hash : hash.slice(0, cut)).slice(1)
  const shown = cut < 0 ? "" : hash.slice(cut + 3)
  const [first, ...rest] = words(where)
  const [view, ...what] = words(shown)
  const at = first
  const named = (sign) => (rest[0] === sign ? (rest[1] ?? "") : "")
  // "SESSION" is its first conversation, and "SESSION.2" another one.
  const [id, number = "1"] = at.split(".")
  const known = chatOf(id)
  const kind = !at ? (view && "view") : at === "roam" ? "roam" : projects?.some((p) => p.id === at) ? "project" : known && (number === "1" || known.others.some((c) => c.id === at)) ? "session" : ""
  return { kind, ...(kind ? { at, thing: named("t"), message: named("m"), view, what: what.join("/") } : { at: "", thing: "", message: "", view: "", what: "" }) }
}

// Every app, and where the person left it, so going back to it goes there.
const left = stored(localStorage, "left", {})
function apps(place) {
  const now = place.kind === "view" && place.view !== "new" ? place.view : place.kind ? "chats" : "home"
  const here = location.hash.slice(1)
  if (now !== "home" && (left[now] !== here || left[""] !== now)) {
    Object.assign(left, { [now]: here, "": now }) // "" is the app before Home
    localStorage.setItem("left", JSON.stringify(left))
  }
  // A chat that is gone is nothing to go back to.
  const known = (at) => /^(-\/new|roam\/t\/)/.test(at) || projects?.some((p) => p.id === at) || sessions.some((s) => s.id === at?.split(/[./]/)[0])
  const chats = known(left.chats) ? left.chats : (sessions.toSorted((a, b) => b.touched - a.touched)[0]?.id ?? "-/new")
  const all = [{ name: "chats", title: "Chats", at: chats }, ...page.views().map((view) => ({ ...view, at: left[view.name] ?? `-/${view.name}` }))]
  // Home is always there, and from Home it is the way back.
  return [{ name: "home", title: "Home", at: now === "home" ? ((all.find((app) => app.name === left[""]) ?? all[0]).at) : "" }, ...all]
}

let wanted = "" // the message that the address names, until it was shown

function show() {
  const place = placeNow()
  const [id, number = "1"] = place.at.split(".")
  const known = place.kind === "session" ? chatOf(id) : null
  const conversation = known ? `${id}.${number}` : undefined
  if (current?.conversation !== conversation) {
    page.forget("item/")
    page.forgetPlaces() // the same path can be on another computer
    const before = current?.id
    current = known ? opened(known, conversation) : null
    if (current && place.message) current.around = Number(place.message)
    // Another chat can have other keys, and so other models.
    if (current?.id !== before && page.names("providers").length) loadProviders()
    // A server side can answer something else for another session.
    for (const name of page.names("")) if (/^[^/]+\/[^/]+$/.test(name) && !/^(item|access|doing|parts)\//.test(name)) load(name)
  } else if (current) Object.assign(current, known)
  document.title = known?.others.find((c) => c.id === conversation)?.title ?? known?.title ?? "Roam"
  page.setData({ place, sessions, archived, apps: apps(place), ...view(current) })
  page.tidy()
  showBeside()
  // Before all sessions are there, nobody knows what the address means.
  if (place.kind && location.hash !== shownHash) {
    wanted = place.message
    shownHash = location.hash
  }
  reveal()
  seen()
  if (current) read(current)
}

// Reads the conversations that parts show next to the one on screen, and forgets those that nobody shows any more.
function showBeside() {
  const shown = page.scopes()
  for (const id of beside.keys()) if (!shown.includes(id)) {
    beside.delete(id)
    page.forget(`${id}|`)
  }
  for (const id of shown) {
    const known = [chatOf(id.split(".")[0])].find((s) => s?.others.some((c) => c.id === id))
    if (!known) continue
    const s = beside.get(id)
    if (s) Object.assign(s, known)
    else beside.set(id, opened(known, id))
    page.setData(named(beside.get(id), view(beside.get(id))))
    read(beside.get(id))
  }
}

let shownHash = ""
// The page scrolls to the message that the address names, once the log is read that far.
function reveal() {
  // Several items can be of one event. What was said counts, and not a step on the way to it.
  const all = wanted ? (current?.items.filter((i) => i.id === wanted) ?? []) : []
  const item = all.find((i) => i.kind !== "thinking" && i.kind !== "tool") ?? all[0]
  if (!item) {
    // It isn't in what was read of the log.
    const at = Number(wanted)
    if (wanted && current?.upTo >= 0 && (at < current.first || (current.more && at >= current.lines))) readAgain(current, at)
    return
  }
  wanted = ""
  // One far up, or among the steps of a run, isn't drawn yet.
  page.tell("chat/chat", { name: "reveal", value: item.key })
  page.reveal(item.key)
}

// The answer on the screen is one the person has seen. It is told once, and the list then comes again without its mark.
function seen() {
  const s = current
  // A session's news are those of its first conversation. Whoever reads further up hasn't seen what came at the end.
  if (!s || !page.isAtEnd("log") || s.conversation !== `${s.id}.1` || document.visibilityState !== "visible" || s.answered <= s.read) return
  s.read = s.answered
  post(`/api/sessions/${s.id}/read`, { at: s.answered }).catch(() => {})
}
document.addEventListener("visibilitychange", seen)
document.addEventListener("visibilitychange", () => [current, ...beside.values()].forEach((s) => s && giveBack(s)))

// ---- Data that is only fetched when a part reads it

async function load(name) {
  if (name.includes("|")) return setTimeout(showBeside)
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
  if (name === "narrow") {
    const tick = () => page.setData({ narrow: phone.matches })
    phone.addEventListener("change", tick)
    return setTimeout(tick)
  }
  if (name === "choice") return page.setData({ choice: await get("/api/choice", null) })
  if (name === "picked") return
  // A name for this visit that no other page has, also not a copy of this tab.
  if (name === "visit") return setTimeout(() => page.setData({ visit: [...crypto.getRandomValues(new Uint32Array(3))].map((n) => n.toString(36)).join("") }))
  if (name === "offset") return setTimeout(() => page.setData({ offset: -new Date().getTimezoneOffset() }))
  if (name === "done") return
  if (name.startsWith("doing/")) return loadDoing(name)
  if (name === "providers") return loadProviders()
  if (name === "commands") return // the core has them
  if (name === "requests" || name === "requests/past") return loadRequests()
  if (name === "me") return loadMe()
  if (name.startsWith("access/")) {
    const got = await ask("/api/people/shared", { at: name.slice(7) })
    return inUse(name) && page.setData({ [name]: got.ok ? got.answer : { problem: got.value } })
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
// What closed while its answer was on the way is dropped already. Kept after that, it would never be asked for again and get old.
const inUse = (name) => page.names(name).includes(name)
async function fetchData(name, plugin, method, rest, one) {
  do {
    one.again = false
    // What follows the method is its argument, as one text. The plugin's name can have the version it was made for.
    const arg = rest.join("/")
    const got = await ask(`/api/ask/${plugin}/${method}`, !rest.length ? undefined : arg.startsWith("{") ? JSON.parse(arg) : arg)
    if (got.answer?.final) finals.add(name)
    // A part that asked for one thing, such as a folder, says itself what is wrong with it.
    // Someone whose role is too low simply has no such data.
    if (!inUse(name)) break
    // What is shown stays while its plugin is down. It says itself when it is up again, and the page asks again after a lost connection.
    if (got.away && page.knows(name)) continue
    page.setData(got.ok || got.refused ? { [name]: got.answer ?? null } : rest.length ? { [name]: { problem: got.value } } : { problem: `${name}: ${got.value}` })
  } while (one.again)
  asking.delete(name)
  // What was searched before is asked anew the next time.
  if (rest.length) page.tidy()
}
const phone = matchMedia("(width < 48rem)")

// What an agent is at. Its log can grow ten times a second, and nobody reads that fast.
const DOING_MS = 1000
const doing = new Map() // "doing/ID" -> whether to ask again
async function loadDoing(name) {
  if (doing.has(name)) return void doing.set(name, true)
  do {
    doing.set(name, false)
    page.setData({ [name]: await get(`/api/sessions/${name.slice(6)}/doing`, "") })
    await new Promise((go) => setTimeout(go, DOING_MS))
  } while (doing.get(name))
  doing.delete(name)
}
const asking = new Map() // data being asked for -> whether to ask again, and when it is there
const finals = new Set() // data that said it never changes

async function loadProviders() {
  const res = await fetch("/api/models", { headers: { "X-Roam-At": current?.id || placeNow().at || "roam" } }).catch(() => null)
  if (!res?.ok) return failed(res)
  page.setData({ providers: await res.json() })
  return { ok: true, answer: null }
}

// What waits for the person, wherever it was asked, and what is over.
async function loadRequests() {
  for (const name of page.names("requests")) page.setData({ [name]: await get(`/api/${name}`, []) })
}

async function loadMe() {
  const res = await post("/api/people/me").catch(() => null)
  if (res?.status === 401) return location.reload() // signed out, here or from another browser
  if (!res?.ok) return
  const known = await res.json()
  const news = JSON.stringify(projects) !== JSON.stringify(known.projects)
  projects = known.projects
  me = known.id
  page.setData({ me: { ...known, origin: location.origin } })
  if (news && sessions) show()
}

const inOrder = (all) => all.sort((a, b) => Number(b.id) - Number(a.id))
function takeSessions(all) {
  const old = new Map([...sessions, ...archived].map((s) => [s.id, s]))
  const news = all.map((s) => (same(old.get(s.id), s) ? old.get(s.id) : s))
  const kept = (list, now) => (list.length === now.length && list.every((s, i) => s === now[i]) ? list : now)
  sessions = kept(sessions, news.filter((s) => !s.archived))
  archived = kept(archived, news.filter((s) => s.archived))
}
async function refresh() {
  if (!projects) await loadMe()
  const all = await get("/api/sessions", null)
  if (all) {
    whole = true
    takeSessions(all)
  }
  show()
  loadRequests()
}

// Asks for only those that changed, one question at a time.
const stale = new Set()
let freshening = false
async function freshen(id) {
  if (!whole) return
  stale.add(id)
  if (freshening) return
  freshening = true
  while (stale.size) {
    const ids = [...stale]
    stale.clear()
    const got = await get(`/api/sessions?of=${ids.join(",")}`, null)
    if (got) takeSessions(inOrder([...[...sessions, ...archived].filter((s) => !ids.includes(s.id)), ...got]))
  }
  freshening = false
  show()
  loadRequests()
}

// ---- What parts can ask for, as "roam/NAME"

const setSignIn = (now) => page.setData({ "sign-in": (signIn = { step: "", url: "", problem: "", ...now }) })

async function changeKeys(path, body) {
  const done = await ask(path, body)
  return done.ok ? loadProviders() : done
}

// What a press just did, said for some seconds with the way back. A pointer on it keeps it.
const DONE_MS = 7000
let undo = null
let doneTimer
function tellDone(said, call) {
  undo = call ?? null
  clearTimeout(doneTimer)
  page.setData({ done: { said, undo: Boolean(undo) } })
  const end = () => (document.querySelector(".done:hover") ? (doneTimer = setTimeout(end, 1000)) : page.setData({ done: { said: "", undo: false } }))
  if (said) doneTimer = setTimeout(end, DONE_MS)
}

const shownOf = (conversation) => [current, ...beside.values()].find((one) => one?.conversation === conversation)
let picked = null // the model for the next chat in one place
const ACTIONS = {
  done: ({ said, undo }) => tellDone(said, undo),
  async undo() {
    const back = undo
    if (!back) return
    undo = null
    const done = await call(back.to, back.args)
    tellDone("")
    return done
  },
  // When the connection breaks nobody knows whether it arrived, so it is sent again with the same key, which counts once.
  async say({ conversation, text, files, mentions, later }) {
    const key = [...crypto.getRandomValues(new Uint32Array(3))].join("-")
    ACTIONS.later({ conversation, end: true })
    for (let wait = 500; ; wait *= 2) {
      const done = await ask(`/api/sessions/${conversation}/say`, { text, key, files: files ?? [], mentions: mentions ?? [], later: later ?? false })
      if (done.ok || !done.lost || wait > 4000) return done
      await new Promise((go) => setTimeout(go, wait))
    }
  },
  // More of a chat that is only read in part: what was said before it, what comes after it, or with `end` its end.
  earlier({ conversation }) {
    const s = shownOf(conversation)
    if (s) readEarlier(s)
  },
  later({ conversation, end }) {
    const s = shownOf(conversation)
    if (s?.more && !end) {
      s.goesOn = true
      read(s)
    }
    const goes = () => page.toEnd("log", conversation === current?.conversation ? "" : conversation)
    if (end && s?.more) readAgain(s).then(goes)
    else if (end) goes()
  },
  // Takes back a message that the agent hasn't read. With `edit` it goes back into the box.
  async take({ conversation, message, edit }, scope) {
    const s = shownOf(conversation)
    const item = [...(s?.waiting ?? []), ...(s?.items ?? [])].find((one) => one.id === message)
    const done = await ask(`/api/sessions/${conversation}/take`, { message })
    if (done.ok && edit && item) page.tell(COMPOSER, { name: "back", value: draftOf(item) }, scope)
    return done
  },
  people: ({ what, ...rest }) => ask(`/api/people/${what}`, rest),
  // What a plugin asks on its own belongs to no chat, and its id is the call.
  async answer({ conversation, call, value }) {
    const done = await (conversation ? ask(`/api/sessions/${conversation}/answer`, { call, value: value ?? null }) : ask("/api/requests/answer", { id: call, value: value ?? null }))
    loadRequests()
    return done
  },
  stop: ({ conversation }) => ask(`/api/sessions/${conversation}/stop`),
  // Without a conversation it is what the next chat starts with.
  // With a place it is only for the next chat that begins there, because that place has a model of its own.
  async choose({ conversation, model, level, at }) {
    if (!conversation && at) return page.setData({ picked: (picked = { model, level, at }) })
    const done = await ask(conversation ? `/api/sessions/${conversation}/model` : "/api/choice", { model, level })
    if (done.ok) page.setData({ choice: { model, level } })
    return done
  },
  async new({ cwd, at, on, text, files, mentions, model, level }) {
    const own = model ? { model, level: level ?? "" } : picked?.at === (at ?? "roam") ? { model: picked.model, level: picked.level } : {}
    const made = await ask("/api/sessions", { cwd: cwd ?? "", at: at ?? "roam", on: on ?? "", text: text ?? "", files: files ?? [], mentions: mentions ?? [], ...own })
    if (!made.ok) return made
    if (picked) page.setData({ picked: (picked = null) })
    await refresh()
    page.go(made.answer.id)
    return made
  },
  part: ({ part, name, value }, scope) => (page.tell(part, { name, value: value ?? "" }, scope) ? undefined : { ok: false, value: `${part} is not on the page` }),
  run: ({ command }) => (page.run(command) ? undefined : { ok: false, value: "That can't be done here" }),
  go: ({ to }) => page.go(to.replace(/^#/, "")),
  copy: ({ text }) => navigator.clipboard.writeText(text),
  paste: async () => ({ ok: true, answer: await navigator.clipboard.readText() }),
  providers: loadProviders,
  // The secret half of a sign-in waits in this tab until the person is back.
  async "sign-in"({ provider, at }) {
    setSignIn({})
    const started = await ask("/api/ask/keys/sign-in", { provider, back: `${location.origin}/signed-in` })
    if (!started.ok) return started
    sessionStorage.setItem("sign-in", JSON.stringify({ at: at || "roam", provider, sign_in: started.answer }))
    if (provider === "openrouter") location.assign(started.answer.url)
    else setSignIn({ step: "paste", url: started.answer.url })
    return started
  },
  async "signed-in"({ address }) {
    const started = JSON.parse(sessionStorage.getItem("sign-in"))
    if (!started) return { ok: false, value: "That sign-in was started in another tab. Start again." }
    const done = await changeKeys("/api/ask/keys/signed-in", { ...started, address })
    if (done.ok) {
      sessionStorage.removeItem("sign-in")
      setSignIn({})
    }
    return done
  },
  save: ({ frame, yes }) => void page.saveFile(frame, yes === true),
  "forget-sign-in": () => setSignIn({}),
  "forget-problem": () => page.setData({ problem: "" }),
}

// The texts an action can't do without.
const NEEDS = { earlier: ["conversation"], later: ["conversation"], part: ["part", "name"], people: ["what"], say: ["conversation", "text"], stop: ["conversation"], take: ["conversation", "message"], answer: ["conversation", "call"], choose: ["conversation", "model", "level"], done: ["said"], run: ["command"], go: ["to"], copy: ["text"], save: ["frame"], "sign-in": ["provider"], "signed-in": ["address"] }

// `scope` is the conversation that the part which asks shows, when it isn't the one on screen.
async function call(to, args, scope, again) {
  for (let wait = 500; ; wait = Math.min(wait * 2, 8000)) {
    const done = await callOnce(to, args, scope)
    if (!again || done.ok || !done.away) return done
    await new Promise((go) => setTimeout(go, wait))
  }
}
async function callOnce(to, args, scope) {
  const [plugin, name] = to.split("/")
  const missing = plugin === "roam" ? (NEEDS[name] ?? []).filter((one) => typeof args?.[one] !== "string") : []
  if (missing.length) return { ok: false, value: `${to} needs ${missing.join(" and ")} in its args` }
  let done
  try {
    done = plugin === "roam" ? ((await (ACTIONS[name] ?? (() => ({ ok: false, value: `there is no ${to}` })))(args ?? {}, scope)) ?? { ok: true, answer: null }) : await ask(`/api/ask/${plugin}/${name}`, args)
  } catch (error) {
    done = { ok: false, value: String(error.message ?? error) }
  }
  return done
}

// ---- Plugins. Each one is swapped by itself, only when its version changed.

let loading = Promise.resolve()
// The built-in ones come in one file at the first visit, and one by one when there are new ones later.
async function unpack(version) {
  const res = await fetch(`/pack/${version}`).catch(() => null)
  if (!res?.ok) return new Map()
  const all = new Uint8Array(await res.arrayBuffer())
  let at = all.indexOf(10) + 1
  return new Map(JSON.parse(new TextDecoder().decode(all.subarray(0, at))).map(([name, size]) => [name, all.subarray(at, (at += size))]))
}
async function codeOf({ name, version }) {
  const code = await fetch(`/code/${name}/${version}`).catch(() => null)
  return code?.ok ? code.arrayBuffer() : null
}
async function loadPlugins(first) {
  const list = first?.plugins ?? (await get(safe ? "/api/page/built-in" : "/api/page", null))
  if (!list) return
  const gone = [...versions.keys()].filter((name) => !list.some((p) => p.name === name))
  for (const name of gone) {
    versions.delete(name)
    page.remove(name)
  }
  const pack = first?.pack ? await unpack(first.pack) : new Map()
  // All of them at the same time, because the browser has more than one thread for it.
  const next = await Promise.all(
    list
      .filter(({ name, version }) => versions.get(name) !== version)
      .map(async (one) => {
        const bytes = (one.packed && pack.get(one.name)) || (await codeOf(one))
        return bytes && { name: one.name, version: one.version, code: await WebAssembly.compile(bytes).catch((error) => error) }
      }),
  )
  const got = next.filter(Boolean)
  for (const { name, version } of got) versions.set(name, version)
  if (got.length || gone.length) {
    await page.swap(got)
    page.setData({ apps: apps(placeNow()) })
    // One that needs all of a chat came, while only a part of it is read.
    if (readsAll()) for (const s of [current, ...beside.values()]) if (s?.from || s?.more) readAgain(s)
  }
  for (const { name, version } of got) {
    const loaded = Promise.all(page.names("").filter((one) => one.split(/[@/]/)[0] === name && one.includes("/")).map(load))
    // Tells the agent what its change looks like, because it can't see the page. Not before its data is there, which nothing else waits for.
    if (/^\d/.test(version)) loaded.then(() => post("/api/drawn", { plugin: name, version, parts: page.drawn(name) })).catch(() => {})
  }
}
const pluginsChanged = (first) => (loading = loading.then(() => loadPlugins(first)))

onhashchange = show
if (location.hash.startsWith("#signed-in?")) {
  const address = location.href.replace("#signed-in", "")
  history.replaceState(null, "", "/") // the code works once, but it needn't stay in the address bar
  signIn = { step: "back", url: "", problem: "" }
  ACTIONS["signed-in"]({ address }).then((done) => setSignIn({ step: "back", problem: done.ok ? "" : done.value }))
}
let version = ""
const isVersion = (now) => {
  version = now
  today = Number(now.split(" ").at(-1)) || today
}
if (beginning) {
  isVersion(beginning.version)
  projects = beginning.me.projects
  me = beginning.me.id
  whole = beginning.all
  takeSessions(inOrder(beginning.sessions))
  page.setData({ me: { ...beginning.me, origin: location.origin } })
  show()
  pluginsChanged(beginning)
}
const changes = new EventSource("/api/changes")
// The first thing that comes, also after a lost connection, so nothing written meanwhile is missed.
changes.addEventListener("hello", ({ data: now }) => {
  // Roam's own code can change too. What parts remember survives the reload.
  if (version && now !== version) return location.reload()
  isVersion(now)
  refresh()
  pluginsChanged()
  loadMe()
  for (const name of page.names("")) if (name.includes("/") && !name.startsWith("parts/")) load(name)
})
changes.onmessage = ({ data: id }) => {
  const [session, number] = id.split(".")
  if (!chatOf(session)) freshen(session)
  const s = shownOf(id)
  if (s) read(s)
  if (number === "1" && page.names(`doing/${session}`).length) load(`doing/${session}`)
}
changes.addEventListener("people", () => {
  refresh()
  loadMe() // also without a part that reads it: the page needs the projects itself
  for (const name of page.names("access/")) load(name)
})
changes.addEventListener("sessions", ({ data: id }) => freshen(id))
changes.addEventListener("page", () => pluginsChanged())
changes.addEventListener("data", (event) => {
  if (event.data === "keys" && page.names("providers").length) loadProviders()
  for (const name of page.names("")) if (name.split(/[@/]/)[0] === event.data && name.includes("/") && !finals.has(name)) load(name)
})
