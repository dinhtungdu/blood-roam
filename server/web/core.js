// The page's core. It knows nothing about chats or sessions: plugins draw everything, in slots.
// A plugin's code is WebAssembly built from Blood. It keeps nothing itself, so the core can swap it while the page is open.

const encoder = new TextEncoder()
const decoder = new TextDecoder()

// Turns a build into a function that asks it something. A crash can leave its memory broken, so the next call gets a fresh copy.
function load(code) {
  let e
  const start = () => {
    e = new WebAssembly.Instance(code).exports
    e.__wasm_call_ctors?.()
  }
  start()
  return (question) => {
    const text = encoder.encode(JSON.stringify(question))
    try {
      for (let room = 65536; ; ) {
        const from = e.blood_alloc(text.length, 16) >>> 0
        const to = e.blood_alloc(room, 16) >>> 0
        if (!from || !to) throw new Error("the plugin is out of memory")
        new Uint8Array(e.memory.buffer).set(text, from)
        const size = Number(e.part(from, text.length, to, room))
        const answer = size <= room ? decoder.decode(new Uint8Array(e.memory.buffer, to, size)) : null
        e.blood_free(from, text.length)
        e.blood_free(to, room)
        if (answer !== null) return JSON.parse(answer)
        room = size
      }
    } catch (error) {
      start()
      throw error
    }
  }
}

// Whether two pieces of data say the same.
export function same(a, b) {
  if (a === b) return true
  if (!a || !b || typeof a !== "object" || typeof b !== "object" || Array.isArray(a) !== Array.isArray(b)) return false
  const names = Object.keys(a)
  return names.length === Object.keys(b).length && names.every((name) => Object.hasOwn(b, name) && same(a[name], b[name]))
}

// What the person sees of these is a property, which stops following the attribute once they touched the field.
function follow(el, name, value) {
  if (name === "value" && el.hasAttribute("on-write")) return refill(el, value ?? "")
  if (name === "value" && el.type !== "file" && el.value !== undefined && el.value !== value) {
    el.value = value ?? ""
    // Where the cursor goes when a part wrote in the middle of a text.
    const at = el.getAttribute("cursor")
    if (at && document.activeElement === el) setTimeout(() => el.value === value && el.setSelectionRange(Number(at), Number(at)))
  }
  if (name === "selected") el.selected = value !== null
  if (name === "checked") el.checked = value !== null
}

// A field with `on-write` that others write in too gets a new text around the cursor. Not while a letter is made of several keys, which that would break off.
// `el.told` is the text in it that its part knows of.
let composing = null
function refill(el, value) {
  if (el === composing || el.value === value) return
  const old = el.value
  const most = Math.min(old.length, value.length)
  let start = 0
  while (start < most && old[start] === value[start]) start++
  let end = 0
  while (end < most - start && old.at(-1 - end) === value.at(-1 - end)) end++
  const last = value.length - end
  // Between two changes it is found by the words after it, or else by those before it.
  const find = (at) => {
    for (let size = 32; size; size >>= 1) for (const [from, to] of [[at, at + size], [at - size, at]]) {
      if (from < 0 || to > old.length) continue
      const words = old.slice(from, to)
      let best = -1
      for (let i = value.indexOf(words, Math.max(0, start - size)); i >= 0 && i <= last; i = value.indexOf(words, i + 1)) if (best < 0 || Math.abs(i - from) < Math.abs(best - from)) best = i
      if (best >= 0) return best + at - from
    }
    return Math.min(at, last)
  }
  const put = (at) => (at <= start ? at : at >= old.length - end ? at + value.length - old.length : find(at))
  const [from, to, way, top] = [put(el.selectionStart), put(el.selectionEnd), el.selectionDirection, el.scrollTop]
  el.value = el.told = value
  el.setSelectionRange(from, to, way)
  el.scrollTop = top
}

// When something was, on the person's own clock: "14:05", "Yesterday 14:05", "Monday 14:05", "3 Dec, 14:05".
function when(ms) {
  const at = new Date(ms)
  const day = (d) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()
  const days = Math.round((day(new Date()) - day(at)) / 86_400_000)
  const time = at.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
  if (days <= 0) return time
  if (days === 1) return `Yesterday ${time}`
  if (days < 7) return `${at.toLocaleDateString([], { weekday: "long" })} ${time}`
  const year = at.getFullYear() === new Date().getFullYear() ? undefined : "numeric"
  return `${at.toLocaleDateString([], { day: "numeric", month: "short", year })}, ${time}`
}

const PRESSED = "a, button, input, textarea, select, label, summary"
const phone = matchMedia("(width < 48rem)")
const still = matchMedia("(prefers-reduced-motion: reduce)")

// What tells an element apart from its neighbors. A slot is known by its name too.
const keyOf = (n) => n.id || (n.nodeName === "ROAM-SLOT" ? `${n.getAttribute("name")}:${n.getAttribute("key")}` : n.getAttribute?.("key")) || ""

// Changes `old` into `next` and keeps what is the same, so focus, scrolling and what the person typed stay.
// A slot belongs to other plugins: only its attributes change here.
function morph(old, next) {
  const keyed = new Map([...old.childNodes].filter(keyOf).map((n) => [n.nodeName + keyOf(n), n]))
  // Items that are gone go first. Otherwise the ones after them would be moved, and a moved element loses its focus and scrolling.
  const wanted = new Set([...next.childNodes].filter(keyOf).map((n) => n.nodeName + keyOf(n)))
  for (const [key, n] of keyed) if (!wanted.has(key)) n.remove()
  let at = old.firstChild
  for (const n of [...next.childNodes]) {
    const key = keyOf(n)
    let o = key ? keyed.get(n.nodeName + key) : at
    if (!o || o.nodeName !== n.nodeName || (!key && keyOf(o))) {
      old.insertBefore(n, at)
      continue
    }
    if (o === at) at = at.nextSibling
    else old.insertBefore(o, at)
    if (n.nodeType !== 1) {
      if (o.data !== n.data) o.data = n.data
      continue
    }
    if (o.nodeName !== "ROAM-SLOT") morph(o, n)
    // Whether a box or dialog is open is the person's choice once it is there.
    const kept = (name) => (name === "open" && (o.nodeName === "DETAILS" || o.nodeName === "DIALOG")) || (name === "style" && (o.hasAttribute("at-press") || o.raised))
    for (const { name } of [...o.attributes]) {
      // `data-now-` is what the core itself says of an element.
      if (n.hasAttribute(name) || kept(name) || name.startsWith("data-now-")) continue
      o.removeAttribute(name)
      follow(o, name, null)
    }
    for (const { name, value } of n.attributes) {
      if (o.getAttribute(name) === value || kept(name)) continue
      o.setAttribute(name, value)
      follow(o, name, value)
    }
  }
  while (at) {
    const gone = at
    at = at.nextSibling
    gone.remove()
  }
}

// ---- Keys, written as in "mod+shift+e", or two steps as in "mod+; right". `mod` is Cmd on a Mac and Ctrl elsewhere.
const APPLE = /^(Mac|iPhone|iPad|iPod)/.test(navigator.platform)
const HELD = ["mod", "ctrl", "alt", "shift", "super"]
const NAMED_KEYS = { Escape: "escape", Enter: "enter", Tab: "tab", " ": "space", Backspace: "backspace", Delete: "delete", Insert: "insert", Home: "home", End: "end", PageUp: "pageup", PageDown: "pagedown", ArrowUp: "up", ArrowDown: "down", ArrowLeft: "left", ArrowRight: "right" }
const SIGNS = { Backquote: "`", Minus: "-", Equal: "=", BracketLeft: "[", BracketRight: "]", Backslash: "\\", Semicolon: ";", Quote: "'", Comma: ",", Period: ".", Slash: "/", NumpadAdd: "=", NumpadSubtract: "-" }
const ONLY_HELD = ["Meta", "Control", "Alt", "AltGraph", "Shift", "CapsLock", "Fn", "OS", "Super", "Hyper"]
// One press as a step. A letter is what the keyboard says it is, and where it says something else, as with Option on a Mac, it goes by its place.
function stepOf({ key, code, metaKey, ctrlKey, altKey, shiftKey }) {
  const letter = key.toLowerCase()
  const name = /^[a-z0-9]$/.test(letter) ? letter : (NAMED_KEYS[key] ?? (/^F\d+$/.test(key) ? letter : (SIGNS[code] ?? /^(?:Key|Digit)(.)$/.exec(code)?.[1].toLowerCase())))
  if (!name) return ""
  const held = { mod: APPLE ? metaKey : ctrlKey, ctrl: APPLE && ctrlKey, alt: altKey, shift: shiftKey, super: !APPLE && metaKey }
  return [...HELD.filter((one) => held[one]), name].join("+")
}
// The same for a key that someone wrote, so both can be compared.
function keyText(text) {
  return String(text).trim().toLowerCase().split(/\s+/).map((step) => {
    const parts = step === "+" ? ["+"] : step.split("+")
    const name = parts.pop()
    const held = parts.map((one) => (!APPLE && one === "ctrl" ? "mod" : APPLE && one === "super" ? "mod" : one))
    return [...HELD.filter((one) => held.includes(one)), name].join("+")
  }).join(" ")
}
const isPlain = (step) => !/(mod|ctrl|alt|super)\+/.test(step) && !/^(shift\+)?f\d+$/.test(step)
const CAPS = APPLE ? { ctrl: "⌃", alt: "⌥", shift: "⇧", mod: "⌘", super: "⌘" } : { mod: "Ctrl", ctrl: "Ctrl", alt: "Alt", shift: "Shift", super: "Win" }
const CAP_ORDER = APPLE ? ["ctrl", "alt", "shift", "mod"] : HELD
const KEY_CAPS = { escape: "Esc", enter: "Enter", tab: "Tab", space: "Space", backspace: "Backspace", delete: "Del", pageup: "Page up", pagedown: "Page down", up: "↑", down: "↓", left: "←", right: "→" }
const capsOf = (key) => key.split(" ").map((step) => {
  const held = step.split("+")
  const name = held.pop()
  return [...CAP_ORDER.filter((one) => held.includes(one)).map((one) => CAPS[one]), KEY_CAPS[name] ?? name.toUpperCase()]
})

// What an iframe with `page` always is. The server says the same about its address, so it has no origin of ours even when one of them is lost.
const FRAME = { src: "/frame", sandbox: "allow-scripts allow-forms allow-modals", referrerpolicy: "no-referrer" }
const MOST_WAITING = 100 // calls of one frame that aren't answered yet
const MOST_KEPT = 1_000_000 // letters that one frame keeps in this browser
const FRAMES_KEPT = 50

// The name of a file that something in a frame chose, as a plain one: without a path, signs that can't be seen or that turn the text around, and not too long.
function plainName(name) {
  const text = name.normalize("NFC").replace(/[/\\:*?"<>|]/g, " ").replace(/\s+/g, " ").replace(/\p{C}/gu, "").trim().replace(/^\.+/, "")
  const end = /\.[\p{L}\p{N}]{1,16}$/u.exec(text)?.[0] ?? ""
  return [...text.slice(0, text.length - end.length)].slice(0, 100).join("").trim() + end || "file"
}

const DEEPEST = 60 // boxes inside each other. More than this means a part draws itself.

// `call(to, args)` does what a part asks for outside it and answers { ok, answer } or { ok: false, value }.
// `need(name)` is asked once for data that a part reads and the page doesn't have yet.
// `report(plugin, error)` tells the server what broke, so the agent can read it.
// `older(version, name, value)` turns something Roam gives into what it was in an older version, and `newer` what an older plugin asks into today's.
// `atEnd()` is told when the person is at the end of what they read.
export function createPage(root, { call, need, report, saved, version: today, older, newer, atEnd, upload }) {
  const plugins = new Map() // name -> { ask, version, parts, knows }
  const states = new Map(saved) // place of a part -> its state. It outlives the part's code.
  const data = {}
  const asked = new Set()
  let slots = new Map() // name of a slot -> its parts in order
  let byName = new Map() // "plugin/part" -> the part
  let views = [] // what the parts in the slots "view.NAME" say of themselves
  let commands = [] // what the person can do by name or key: { id, title, icon, keys, terms, first }

  // Leaves out the parts another plugin replaces. A replacement stands where the replaced part did.
  function arrange() {
    const all = [...plugins].flatMap(([plugin, p]) => p.parts.map((part) => ({ ...part, plugin, full: `${plugin}/${part.name}` })))
    byName = new Map(all.map((p) => [p.full, p]))
    const replaced = new Set(all.filter((p) => p.replaces !== p.full && byName.has(p.replaces)).map((p) => p.replaces))
    const place = (p) => byName.get(p.replaces) ?? p
    const kept = all.filter((p) => !replaced.has(p.full)).sort((a, b) => place(a).order - place(b).order || (a.full < b.full ? -1 : 1))
    slots = Map.groupBy(kept, (p) => place(p).slot)
    // So a part can tell whether anything draws a slot it would make.
    data.slots = [...slots.keys()].sort()
    views = kept.filter((p) => place(p).slot.startsWith("view.")).map((p) => ({ name: place(p).slot.slice(5), title: p.title ?? "", icon: p.icon ?? "", settings: p.settings ?? "" }))
    commands = [...plugins].flatMap(([plugin, p]) => (p.commands ?? []).map((one) => ({ id: `${plugin}/${one.name}`, title: one.title, icon: one.icon ?? "", keys: one.keys ?? [], terms: one.terms ?? [], first: one.first ?? 0 })))
    asked.add("parts/keys")
  }

  // ---- Commands. One can be done while an element with `runs`, its name, is on the page, and doing it presses that element.
  // The slot `keys` gives changes to their keys, which count in their order.
  function keysFor(id, own) {
    let keys = own.map((key) => ({ key: keyText(key), by: "" }))
    for (const one of data["parts/keys"] ?? []) {
      if (one.command !== id) continue
      const gone = (one.remove ?? []).map(keyText)
      const more = (one.add ?? []).map(keyText).filter((key) => !keys.some((k) => k.key === key))
      keys = [...keys.filter((k) => !gone.includes(k.key)), ...more.map((key) => ({ key, by: one.by }))]
    }
    return keys
  }
  const runsWhat = (el) => {
    const name = el.getAttribute("runs")
    return name.includes("/") ? name : `${el.closest("roam-part").entry.plugin}/${name}`
  }
  // What can be pressed for a command now. While a dialog is open only what is in it counts.
  function pressable() {
    const dialog = [...root.querySelectorAll("dialog[open]")].at(-1)
    return [...(dialog ?? root).querySelectorAll("[runs]")].filter((el) => !el.disabled)
  }
  // The nearest to where the cursor is.
  function elementFor(ids) {
    const all = pressable().filter((el) => ids.includes(runsWhat(el)))
    for (let at = document.activeElement; at && all.length > 1; at = at.parentElement) {
      const near = all.find((el) => at.contains(el))
      if (near) return near
    }
    return all[0]
  }
  let known = ""
  function tellCommands() {
    if (!asked.has("commands")) return
    // Under an open dialog it is still what the page can do.
    const here = new Set(those("[runs]").filter((el) => !el.disabled && !el.closest("dialog")).map(runsWhat))
    const now = commands.map((one) => ({ ...one, keys: keysFor(one.id, one.keys).map((k) => ({ ...k, caps: capsOf(k.key) })), here: here.has(one.id) }))
    const text = JSON.stringify(now)
    if (text === known) return
    known = text
    setData({ commands: now })
  }
  let step1 = "" // the first of two steps, until the next press
  addEventListener("keydown", (event) => {
    if (event.defaultPrevented || event.isComposing || ONLY_HELD.includes(event.key)) return
    const step = stepOf(event)
    const first = step1
    step1 = ""
    if (!step) return
    if (first && step === "escape") return event.preventDefault()
    const { target } = event
    // What is typed is for the field.
    if (!first && isPlain(step) && target.closest?.("input:not([type=checkbox], [type=radio]), textarea, select, [contenteditable]")) return
    const key = first ? `${first} ${step}` : step
    const all = commands.flatMap((one) => keysFor(one.id, one.keys).map((k) => ({ id: one.id, key: k.key })))
    // A key that begins one of two steps waits for the second, also when it is a key by itself.
    if (!first && elementFor(all.filter((k) => k.key.startsWith(`${step} `)).map((k) => k.id))) {
      event.preventDefault()
      step1 = step
      return
    }
    const el = elementFor(all.filter((k) => k.key === key).map((k) => k.id))
    if (!el) return
    event.preventDefault()
    if (!event.repeat) el.click()
  })
  for (const kind of ["pointerdown", "focusin"]) addEventListener(kind, () => (step1 = ""), true)
  // A field with `on-chord` is told what is pressed in it, as a key. A second press within a second makes two steps. Plain letters are typed as usual.
  root.addEventListener("keydown", (event) => {
    const el = event.target.closest?.("[on-chord]")
    if (!el || event.isComposing || ONLY_HELD.includes(event.key)) return
    const step = stepOf(event)
    const before = el.chord && performance.now() - el.chord.at < 1000 ? el.chord.step : ""
    if (!step || (!before && isPlain(step))) return
    event.preventDefault()
    event.stopPropagation()
    el.chord = before ? null : { step, at: performance.now() }
    happened(el.closest("roam-part"), { name: el.getAttribute("on-chord"), value: before ? `${before} ${step}` : step })
  }, true)

  // "parts/SLOT" is what the parts in a place give, which nobody draws there: a list with the `gives` of each, in their order.
  // It is worked out again when something they read changes.
  function gather(name) {
    const got = []
    for (const part of slots.get(name.slice(6)) ?? []) {
      try {
        const { gives } = plugins.get(part.plugin).ask({ part: part.name, given: null, data: reading(part), state: null, what: "draw" })
        if (gives != null) got.push(...[gives].flat().map((one) => ({ ...one, from: part.plugin })))
      } catch (error) {
        report(part.plugin, error)
      }
    }
    return got
  }
  const gathered = () => [...asked].filter((name) => name.startsWith("parts/"))

  // "part:plugin/part" is that very part, also when it is replaced.
  function partsIn(names) {
    for (const name of names.split(" ")) {
      const parts = name.startsWith("part:") ? [byName.get(name.slice(5))].filter(Boolean) : slots.get(name)
      if (parts?.length) return parts
    }
    return []
  }

  // Another plugin can be a newer version by now, so whoever uses it says which one it was made for: "notes@1/list".
  const OWN_DATA = ["roam", "item", "access", "parts", "doing", "requests"]
  function unversioned(plugin, name) {
    const [who, method] = name.split("/")
    return method && who !== plugin && !who.includes("@") && !OWN_DATA.includes(who) ? `${plugin} has to say which version of ${who} it was made for, as in "${who}@1/${method}"` : ""
  }

  function want(name) {
    if (name in data || asked.has(name)) return
    asked.add(name)
    if (name.startsWith("parts/")) data[name] = gather(name)
    else need(name)
  }

  // A slot with `of`, a conversation, shows that one: the parts in it get its chat under the usual names. The page keeps it as "CONVERSATION|item/3".
  const scopeOf = (el) => el.closest("[of]")?.getAttribute("of") ?? ""
  const scoped = (scope, name) => (scope && /^(session$|items$|item\/)/.test(name) ? `${scope}|${name}` : name)
  // The element with an id, in the same conversation as another one.
  const byId = (id, around) => (id ? [...root.querySelectorAll(`#${CSS.escape(id)}`)].find((el) => el.closest("[of]") === around) : undefined)

  // The data a part reads, as far as the page has it.
  function reading(part, scope = "") {
    for (const name of part.reads ?? []) {
      const why = unversioned(part.plugin, name)
      if (why) throw new Error(why)
      want(scoped(scope, name))
    }
    return Object.fromEntries((part.reads ?? []).filter((name) => scoped(scope, name) in data).map((name) => [name, as(part, name, data[scoped(scope, name)])]))
  }

  function givenTo(box) {
    const slot = box.parentNode
    const from = slot.getAttribute("from")
    if (from) {
      const owner = slot.closest("roam-part")?.entry.plugin
      const why = owner && unversioned(owner, from)
      if (why) throw new Error(why)
      const name = scoped(box.scope, from)
      want(name)
      return data[name] ?? null
    }
    const text = slot.getAttribute("given") || "null"
    // A part that draws around the one it replaces hands on what it got itself, perhaps in the shape of an older Roam.
    const outer = slot.closest("roam-part")
    return outer?.told && slot.getAttribute("name").startsWith("part:") && text === outer.told ? outer.given : JSON.parse(text)
  }

  // What a part gets, as the version of Roam that its code was built with knows it.
  const as = (part, name, value) => older(part.knows, name, value)


  function question(part, box, rest) {
    const known = reading(part, box.scope)
    const slot = box.parentNode
    // What the slot's owner says besides the data that it gives.
    if (slot.hasAttribute("from") && slot.hasAttribute("given")) known.with = JSON.parse(slot.getAttribute("given"))
    const given = as(part, slot.getAttribute("from") ?? `given/${slot.getAttribute("name")}`, box.given)
    box.told = given === box.given ? null : JSON.stringify(given)
    return { part: part.name, given, data: known, state: states.get(box.place) ?? null, ...rest }
  }

  function draw(box, now = true) {
    const next = document.createElement("template")
    try {
      box.given = givenTo(box)
      next.innerHTML = plugins.get(box.entry.plugin).ask(question(box.entry, box, { what: "draw" })).html ?? ""
    } catch (error) {
      report(box.entry.plugin, error)
      next.innerHTML = `<p class="error" role="alert"></p>`
      next.content.firstChild.textContent = `${box.entry.full} crashed. The rest of the page still works.`
    }
    for (const el of next.content.querySelectorAll("textarea[value]")) el.value = el.getAttribute("value")
    // While what comes in place of a list is on its way, the list stays.
    const late = box.given === null && box.parentNode.hasAttribute("keeps") && Boolean(box.firstChild)
    box.parentNode.toggleAttribute("data-now-late", late)
    if (late) return
    if (!now && holdsStill(box, next.content)) return
    for (const el of next.content.querySelectorAll("time[at]")) el.textContent = when(Number(el.getAttribute("at")))
    for (const el of next.content.querySelectorAll("iframe[page]")) for (const [name, value] of Object.entries(FRAME)) el.setAttribute(name, value)
    morph(box, next.content)
    tend(box)
    for (const slot of box.querySelectorAll("roam-slot")) if (slot.closest("roam-part") === box) fill(slot)
  }

  function fill(slot) {
    const parts = partsIn(slot.getAttribute("name"))
    const outer = slot.closest("roam-part")
    if (outer?.depth > DEEPEST) return report(outer.entry.plugin, `${outer.entry.full} draws itself without end`)
    const old = new Map([...slot.children].map((box) => [box.entry.full, box]))
    const path = `${outer?.place ?? ""}>${slot.getAttribute("name")}:${slot.getAttribute("key") ?? ""}`
    const boxes = parts.map((part) => {
      const box = old.get(part.full) ?? document.createElement("roam-part")
      box.entry = part
      box.place = `${path}/${part.full}`
      box.depth = (outer?.depth ?? 0) + 1
      box.scope = scopeOf(slot)
      return box
    })
    for (const [i, box] of boxes.entries()) if (slot.children[i] !== box) slot.insertBefore(box, slot.children[i] ?? null)
    while (slot.children.length > boxes.length) slot.lastChild.remove()
    const given = `${slot.getAttribute("given")} ${slot.getAttribute("from")}`
    for (const box of boxes) {
      const seen = `${plugins.get(box.entry.plugin).version} ${box.scope} ${given}`
      if (box.seen === seen) for (const inner of box.querySelectorAll("roam-slot")) inner.closest("roam-part") === box && fill(inner)
      else {
        box.seen = seen
        draw(box)
      }
    }
  }

  // ---- A list with `keep-still` stays as it is while a person points at it or scrolls. What comes, goes or changes places meanwhile
  // is drawn a moment after they left off, so nobody presses the row that has just come under their finger.
  const REST = 1200
  const LATE = 350 // who presses this soon after rows changed places meant what stood there before
  const late = new Set() // the parts to draw then
  let busy = -REST
  let resting
  const rowsOf = (list) => [...list.querySelectorAll("[key]")].map((row) => row.getAttribute("key"))
  function holdsStill(box, next) {
    // Only a list that this part drew itself. Around it stands the whole page, which goes on when a row was pressed.
    const list = [...box.querySelectorAll("[keep-still]")].find((one) => one.closest("roam-part") === box)
    if (!list) return false
    const [stood, rows] = [rowsOf(list), rowsOf(next)]
    if (stood.every((key, i) => rows[i] === key)) return false
    if (performance.now() - busy < REST) return late.add(box)
    list.moved = { from: stood, at: performance.now() }
    return false
  }
  function pointsAt({ target }) {
    if (!root.querySelector("[keep-still]") || !(target.closest?.("[keep-still]") || target.querySelector?.("[keep-still]"))) return
    busy = performance.now()
    clearTimeout(resting)
    resting = setTimeout(() => {
      busy = -REST
      for (const box of late) if (box.isConnected) draw(box)
      late.clear()
      settle()
    }, REST)
  }
  for (const kind of ["pointermove", "pointerdown", "scroll"]) root.addEventListener(kind, pointsAt, { capture: true, passive: true })
  let wrong = false
  root.addEventListener("pointerdown", ({ target }) => {
    const { from, at } = target.closest?.("[keep-still]")?.moved ?? {}
    const key = target.closest?.("[key]")?.getAttribute("key")
    wrong = Boolean(from) && performance.now() - at < LATE && from.indexOf(key) !== rowsOf(target.closest("[keep-still]")).indexOf(key)
  }, true)

  // Every element that the core does something with after a draw, in the order of the page. They only come with a draw, so each draw looks for them in what it drew.
  // To look through the whole page is too much for every word of an answer, when a long chat stands there.
  const TENDED = "dialog, [on-back], [runs], [keep-end], [on-seen], [on-fresh], [high-as], [end-of], .tabs, [keep-current], [picks], [autofocus], [on-size]"
  let tended = []
  const drawn = new Set() // the ones of `tended`, and what was drawn since
  function tend(box) {
    for (const el of box.querySelectorAll(TENDED)) drawn.add(el)
  }
  function sortTended() {
    for (const el of drawn) if (!el.isConnected || !el.matches(TENDED)) drawn.delete(el)
    tended = [...drawn].sort((a, b) => (a.compareDocumentPosition(b) & 4 ? -1 : 1))
  }
  const those = (what) => tended.filter((el) => el.isConnected && el.matches(what))

  // ---- What lies over the page: a dialog, and an element with `on-back`, such as a list that slid in. Each is a step of the browser's Back,
  // so Back closes it before it leaves the page.
  let steps = 0
  let leaving = false // this page itself goes back, and nobody pressed anything
  let after = null // where to go once it did
  const layers = () => those("dialog[open], [on-back]")
  function shut(layer) {
    if (layer.nodeName === "DIALOG") layer.close()
    else happened(layer.closest("roam-part"), { name: layer.getAttribute("on-back") })
  }
  function countLayers() {
    if (leaving) return
    const open = layers().length
    if (open > steps) {
      history.pushState({ over: open }, "")
      steps = open
    } else if (open < steps) {
      leaving = true
      history.go(open - steps)
      steps = open
    }
  }
  addEventListener("popstate", () => {
    if (leaving) {
      leaving = false
      const to = after
      after = null
      return to === null ? countLayers() : go(to)
    }
    if (!steps) return
    steps--
    const top = layers().at(-1)
    if (top) shut(top)
  })
  // Going somewhere from a layer closes it, and the new place takes the place of its step.
  function go(to) {
    if (leaving) return void (after = to)
    const open = layers()
    const here = decodeURI(location.hash.slice(1)) === decodeURI(to)
    if (!steps) return void (location.hash = to)
    if (!here) steps = 0
    for (const layer of open) shut(layer)
    if (!here) location.replace(`#${to}`)
  }
  root.addEventListener("close", () => setTimeout(countLayers), true)
  root.addEventListener("click", (event) => {
    if (wrong) {
      wrong = false
      event.stopImmediatePropagation()
      return event.preventDefault()
    }
    const { target } = event
    // Beside a dialog is on its backdrop, which is the dialog itself for the browser.
    if (target.nodeName === "DIALOG" && target.open) {
      const { left, right, top, bottom } = target.getBoundingClientRect()
      if (event.clientX < left || event.clientX > right || event.clientY < top || event.clientY > bottom) target.close()
    }
    const link = target.closest("a[href^='#']")
    if (!link || event.metaKey || event.ctrlKey || event.shiftKey || (!steps && !leaving)) return
    event.preventDefault()
    go(link.getAttribute("href").slice(1))
  }, true)

  // ---- A dialog with `at-press` is a menu at what was pressed last. A phone shows it as a sheet, by its style.
  let pressed = { left: 0, right: 0, top: 0, bottom: 0 }
  for (const kind of ["click", "contextmenu"]) root.addEventListener(kind, (event) => {
    const el = event.target.closest("a, button")
    if (event.target.closest("dialog") || !el) return
    const { clientX: x, clientY: y } = event
    pressed = kind === "click" ? el.getBoundingClientRect() : { left: x, right: x, top: y, bottom: y }
  }, true)
  function toPress(dialog) {
    const { width, height } = dialog.getBoundingClientRect()
    const GAP = 6
    const start = dialog.getAttribute("at-press") === "end" ? pressed.right - width : pressed.left
    const top = pressed.bottom + GAP + height > innerHeight - GAP ? Math.max(GAP, pressed.top - GAP - height) : pressed.bottom + GAP
    dialog.style.setProperty("--left", `${Math.max(GAP, Math.min(start, innerWidth - width - GAP))}px`)
    dialog.style.setProperty("--top", `${top}px`)
  }

  root.addEventListener("keydown", (event) => {
    const el = event.key === "Escape" && !event.isComposing && event.target.closest("[on-escape]")
    if (!el) return
    event.preventDefault()
    happened(el.closest("roam-part"), { name: el.getAttribute("on-escape") })
  })

  // ---- What plugins had before there were commands: a letter with Cmd or Ctrl presses the element with it as its `shortcut`.
  addEventListener("keydown", (event) => {
    if (event.defaultPrevented || !(event.metaKey || event.ctrlKey) || event.altKey || event.isComposing) return
    const el = root.querySelector(`[shortcut="mod+${event.shiftKey ? "shift+" : ""}${CSS.escape(event.key.toLowerCase())}"]`)
    if (!el) return
    event.preventDefault()
    el.click()
  })

  // ---- An element with `flies` is one thing on two places, such as a session's creature on Home and in the bar: it goes from where it stood on
  // the page before to where it stands now. What moves is a copy over the page, so nothing waits for it.
  const standing = () => new Map([...root.querySelectorAll("[flies]")].filter((el) => el.checkVisibility()).map((el) => [el.getAttribute("flies"), { box: el.getBoundingClientRect(), size: Number.parseFloat(getComputedStyle(el).fontSize) }]))
  function fly(before) {
    if (still.matches) return
    for (const el of root.querySelectorAll("[flies]")) {
      const from = before.get(el.getAttribute("flies"))
      if (!from || !el.checkVisibility()) continue
      const to = el.getBoundingClientRect()
      const seen = (box) => box.width > 0 && box.bottom > 0 && box.top < innerHeight
      if (!seen(from.box) || !seen(to)) continue
      const look = getComputedStyle(el)
      const copy = el.cloneNode(true)
      copy.removeAttribute("flies")
      // Words change their size, and a picture its width.
      const scale = el.hasAttribute("style") ? from.box.width / to.width : from.size / Number.parseFloat(look.fontSize)
      Object.assign(copy.style, { position: "fixed", zIndex: 50, left: `${to.left}px`, top: `${to.top}px`, width: `${to.width}px`, height: `${to.height}px`, margin: 0, font: look.font, letterSpacing: look.letterSpacing, color: look.color, transformOrigin: "0 50%", pointerEvents: "none" })
      copy.setAttribute("aria-hidden", "true")
      document.body.append(copy)
      el.style.opacity = 0
      const y = from.box.top + from.box.height / 2 - to.top - to.height / 2
      const moving = copy.animate([{ transform: `translate(${from.box.left - to.left}px, ${y}px) scale(${scale})` }, { transform: "none" }], { duration: 260, easing: "cubic-bezier(0.35, 0, 0.1, 1)" })
      const end = () => {
        copy.remove()
        el.style.removeProperty("opacity")
      }
      moving.onfinish = end
      moving.oncancel = end
      setTimeout(end, 600) // a page that isn't drawn ends no animation
    }
  }

  const boxes = () => [...root.querySelectorAll("roam-part")]

  // The item of the chat that is to be shown, until it was. It is marked for a moment.
  let revealing = null
  function reveal() {
    const slot = root.querySelector(`.log roam-slot[key="${CSS.escape(revealing)}"]`)
    const el = [...(slot?.querySelectorAll("*") ?? [])].find((one) => one.getClientRects().length)
    if (!el) return
    revealing = null
    el.scrollIntoView({ block: "center" })
    // From here on it is what the person reads, and what comes over it doesn't move it.
    const list = slot.closest("[keep-end]")
    list.away = true
    list.last = list.scrollTop
    read(list)
    el.animate([{ background: "var(--semantic-color-background-fill-secondary)" }, { background: "transparent" }], 2500)
  }

  // ---- Frames. An iframe with `page` runs HTML with programs of its own, which can't be trusted. It has an origin of its own, as `frame.html` says, and asks here.
  // `page`, `gets`, `calls` and `gone` name methods of the plugin that draws it, and of no other. What `with` says is in every question, over whatever the frame says.
  const frames = new Map() // iframe -> { name, plugin, told, waiting, file } of the page that is open in it
  const about = (el) => JSON.parse(el.getAttribute("with") || "{}")
  const listed = (el, name) => (el.getAttribute(name) ?? "").split(" ").filter(Boolean)
  const dataOf = (el, name) => `${el.closest("roam-part").entry.plugin}/${name}/${JSON.stringify(about(el))}`
  const post = (el, message) => el.contentWindow?.postMessage(message, "*")
  // What a frame with `keeps` has in this browser for the next time, such as what it couldn't send yet. A frame has no storage of its own.
  // It is kept for the plugin and what `with` says, so no other frame gets it. The oldest goes when there are too many.
  const keptAs = (el) => `frame ${dataOf(el, "")}`
  const keptIn = (el) => {
    try {
      return JSON.parse(localStorage.getItem(keptAs(el))).value
    } catch {
      return null
    }
  }
  function keepFor(el, value) {
    const text = JSON.stringify({ at: Date.now(), value: value ?? null })
    if (text.length > MOST_KEPT) return
    const others = Object.keys(localStorage).filter((name) => name.startsWith("frame ") && name !== keptAs(el))
    const old = others.length < FRAMES_KEPT ? [] : others.toSorted((a, b) => JSON.parse(localStorage.getItem(a)).at - JSON.parse(localStorage.getItem(b)).at)
    for (const name of old.slice(0, others.length - FRAMES_KEPT + 1)) localStorage.removeItem(name)
    try {
      localStorage.setItem(keptAs(el), text)
    } catch (error) {
      console.error(error) // the browser has no more room
    }
  }
  function tellFrame(el) {
    const { told } = frames.get(el)
    for (const name of listed(el, "gets")) {
      const from = dataOf(el, name)
      want(from)
      if (data[from] == null) continue
      const text = JSON.stringify(data[from])
      if (told.get(name) === text) continue
      told.set(name, text)
      post(el, { roam: "data", name, value: data[from] })
    }
  }
  async function openFrame(el) {
    // One that loaded itself again is another one.
    if (frames.has(el)) endFrame(el)
    const { plugin } = el.closest("roam-part").entry
    const f = { name: [...crypto.getRandomValues(new Uint32Array(3))].map((n) => n.toString(36)).join(""), plugin, told: new Map(), waiting: 0, file: null }
    frames.set(el, f)
    const got = await call(`${plugin}/${el.getAttribute("page")}`, about(el), "", true)
    if (frames.get(el) !== f || !el.isConnected) return
    if (!got.ok) return setData({ problem: got.value })
    const look = getComputedStyle(root)
    post(el, { roam: "page", name: f.name, html: String(got.answer?.html ?? ""), kept: el.hasAttribute("keeps") ? keptIn(el) : null, look: listed(el, "look").map((name) => `${name}: ${look.getPropertyValue(name)}`).join("; ") })
    tellFrame(el)
  }
  function endFrame(el) {
    const f = frames.get(el)
    frames.delete(el)
    if (f.file) happened(el.closest("roam-part") ?? f.file.box, { name: f.file.told, fields: { frame: "" } })
    if (el.getAttribute("gone")) call(`${f.plugin}/${el.getAttribute("gone")}`, { ...about(el), frame: f.name })
  }
  function tendFrames() {
    for (const el of [...frames.keys()]) el.isConnected ? tellFrame(el) : endFrame(el)
  }
  // A page that the browser kept and shows again told all of them that they are closed.
  addEventListener("pageshow", ({ persisted }) => persisted && root.querySelectorAll("iframe[page]").forEach((el) => (el.src = FRAME.src)))
  addEventListener("message", async ({ source, data: said }) => {
    if (!source || typeof said?.roam !== "string") return
    const el = [...root.querySelectorAll("iframe[page]")].find((one) => one.contentWindow === source)
    if (!el) return
    if (said.roam === "ready") return openFrame(el)
    const f = frames.get(el)
    if (!f) return
    if (said.roam === "keep") return void (el.hasAttribute("keeps") && keepFor(el, said.value))
    const { id } = said
    const answer = (done) => frames.get(el) === f && post(el, { roam: "answer", id, ok: done.ok, answer: done.answer, value: done.value })
    const refuse = (value) => answer({ ok: false, value })
    if (said.roam === "call") {
      if (!listed(el, "calls").includes(said.to)) return refuse("This page can't ask for that")
      if (f.waiting >= MOST_WAITING) return refuse("Too many calls at once")
      f.waiting++
      const done = await call(`${f.plugin}/${said.to}`, { ...said.args, ...about(el), frame: f.name }, "", true)
      f.waiting--
      answer(done)
    }
    if (said.roam === "save") {
      const told = el.getAttribute("on-save")
      if (!told || !(said.file instanceof Blob) || typeof said.name !== "string") return refuse("It takes a Blob and a name")
      if (f.file) return refuse("Another file still waits for an answer")
      if (!el.checkVisibility() || document.visibilityState !== "visible") return refuse("The person doesn't see it now")
      const box = el.closest("roam-part")
      f.file = { file: said.file, name: plainName(said.name), told, box, answer }
      happened(box, { name: told, fields: { frame: f.name, name: f.file.name, size: String(said.file.size) } })
    }
  })
  // The person's answer to a file that something in a frame wants to save. It is saved as bytes, so nothing in it runs here.
  function saveFile(name, yes) {
    const f = [...frames.values()].find((one) => one.name === name && one.file)
    if (!f) return false
    const { file, name: called, answer } = f.file
    f.file = null
    if (yes) {
      const link = document.createElement("a")
      link.href = URL.createObjectURL(file.slice(0, file.size, "application/octet-stream"))
      link.download = called
      link.click()
      setTimeout(() => URL.revokeObjectURL(link.href), 600_000)
    }
    answer({ ok: true, answer: yes })
    return true
  }

  const FRESH = 10_000
  const fresh = new Set()
  // What only the browser can do once everything is drawn.
  function settle() {
    if (revealing) reveal()
    sortTended()
    for (const dialog of those("dialog")) {
      // One in a hidden place would block the page without being seen.
      let around = dialog.parentElement
      while (getComputedStyle(around).display === "contents") around = around.parentElement
      if (around.checkVisibility() !== dialog.open) dialog.open ? dialog.close() : dialog.showModal()
      if (dialog.open && dialog.hasAttribute("at-press") && !phone.matches) toPress(dialog)
    }
    countLayers()
    tellCommands()
    tendFrames()
    for (const el of those("[keep-end]")) {
      if (!el.kept) {
        el.kept = new ResizeObserver(() => hold(el))
        el.kept.observe(el)
        if (el.firstElementChild) el.kept.observe(el.firstElementChild, { box: "border-box" })
      }
      // Also now: what came and what went can be as high as each other, and nothing tells of that.
      hold(el)
    }
    for (const el of those("[on-seen]")) {
      if (el.watched) continue
      el.watched = true
      const box = el.closest("roam-part")
      const seen = new IntersectionObserver(([one]) => {
        if (!el.isConnected || !one.isIntersecting) return
        seen.disconnect()
        happened(box, { name: el.getAttribute("on-seen") })
      }, { root: el.closest("[keep-end]"), rootMargin: "600px" })
      seen.observe(el)
    }
    // Something that came just now, told once for each `key`, so that it can be opened. Not on a phone, where it would take the place of what is read,
    // and not under someone who writes.
    for (const el of those("[on-fresh]")) {
      const key = el.getAttribute("key")
      if (fresh.has(key)) continue
      fresh.add(key)
      const writing = document.activeElement?.matches("input, textarea") && document.activeElement.value
      if (Date.now() - Number(el.dataset.at) < FRESH && !phone.matches && !writing && document.visibilityState === "visible") setTimeout(() => el.isConnected && happened(el.closest("roam-part"), { name: el.getAttribute("on-fresh") }))
    }
    for (const el of those("[high-as]")) {
      tellHeight(el) // what it is told to can be another element by now
      if (el.measured) continue
      el.measured = new ResizeObserver(() => {
        el.high = `${el.offsetHeight}px`
        tellHeight(el)
      })
      el.measured.observe(el)
    }
    showEnds()
    // Once, when it comes. On a phone that would only bring up the keyboard.
    // The open tab stays in sight when there are more than fit.
    for (const tabs of those(".tabs, [keep-current]")) {
      const open = tabs.querySelector("[aria-current]")
      if (open && tabs.shown !== open) open.scrollIntoView({ block: "nearest", inline: "nearest" })
      tabs.shown = open
    }
    // What rests has no use for the cursor, and a phone's keyboard goes with it.
    if (document.activeElement?.closest("[at-rest]")) document.activeElement.blur()
    // The first is marked until someone goes to another one, also when a better one came in over it.
    for (const list of those("[picks]")) if (!list.moved || !list.querySelector("[aria-selected]")) mark(list, 0)
    for (const el of those("[autofocus]")) {
      if (!el.greeted && !matchMedia("(pointer: coarse)").matches) el.focus()
      el.greeted = true
    }
    for (const el of those("[on-size]")) {
      if (el.sized !== undefined) continue
      el.sized = ""
      sizes.observe(el)
    }
  }
  // Whatever inherits the height is styled anew when it changes. So `high-for` names the one element that needs it, and without that it is the whole page, or the whole chat of an `of`.
  function tellHeight(el) {
    if (!el.high) return
    const [name, only] = [el.getAttribute("high-as"), el.getAttribute("high-for")]
    const to = only ? byId(only, el.closest("[of]")) : (el.closest("[of]")?.firstElementChild ?? document.documentElement)
    if (!to || to.style.getPropertyValue(name) === el.high) return
    to.raised = true
    to.style.setProperty(name, el.high)
  }
  // How many letters fit in an element, as "COLUMNSxROWS". It is told once it is on the page and whenever that changes.
  const sizes = new ResizeObserver((all) => {
    for (const { target: el, contentRect } of all) {
      const box = el.closest("roam-part")
      if (!box || !contentRect.width) continue
      const letter = document.createElement("i")
      letter.style.cssText = "position: absolute; visibility: hidden; width: 100ch; height: 100lh"
      el.append(letter)
      const { width, height } = letter.getBoundingClientRect()
      letter.remove()
      const size = `${Math.floor((contentRect.width * 100) / width)}x${Math.floor((contentRect.height * 100) / height)}`
      if (size === el.sized) continue
      el.sized = size
      happened(box, { name: el.getAttribute("on-size"), value: size })
    }
  })

  // What scrolls with `keep-end` holds everything in its first element. At its end it stays there while it grows.
  // Further up, what the person reads stays where it is, whatever comes, goes or gets longer over it. Safari before 27 does not do that by itself.
  const NEAR = 80 // this close to the end counts as being there
  const leftOf = (el) => el.scrollHeight - el.scrollTop - el.clientHeight
  // With `keep-end="later"` its end isn't the end, because what comes after it isn't there yet.
  const goesOn = (el) => el.getAttribute("keep-end") === "later"
  const toEnd = (el) => {
    el.scrollTop = el.scrollHeight
    el.last = el.scrollTop
  }
  // Rows can be in slots, which have no box of their own.
  function* rowsIn(el) {
    for (const one of el.children) {
      if (one.nodeName === "ROAM-SLOT" || one.nodeName === "ROAM-PART") yield* rowsIn(one)
      else yield one
    }
  }
  const topIn = (el, row) => row.getBoundingClientRect().top - el.getBoundingClientRect().top
  // The first rows in sight. More than one, because one of them may go.
  function read(el) {
    el.rows = []
    if (!el.away || !el.firstElementChild) return
    const from = el.getBoundingClientRect().top
    for (const row of rowsIn(el.firstElementChild)) {
      const box = row.getBoundingClientRect()
      if (box.height && box.bottom > from) el.rows.push({ row, top: box.top - from })
      if (el.rows.length === 4) break
    }
  }
  // Runs after the page was laid out and before it is painted, so nobody sees it move.
  function hold(el) {
    // What was just pressed stays under the finger, also at the end.
    const pressed = el.pressed && performance.now() - el.pressed.at < 400 && el.pressed.row.isConnected ? el.pressed : null
    if (goesOn(el)) el.away = true
    if (!el.away && !pressed) toEnd(el)
    // An iPhone stops a list that still runs when it is moved, so it is left alone meanwhile.
    else if (pressed || performance.now() - (el.moved ?? 0) > 120) {
      const kept = pressed ?? el.rows?.find(({ row }) => row.isConnected)
      const off = kept ? topIn(el, kept.row) - kept.top : 0
      if (Math.abs(off) > 1) el.scrollTop += off
      el.away = leftOf(el) > NEAR || goesOn(el)
      el.last = el.scrollTop
    }
    read(el)
    showEnds()
  }
  // Before anything is drawn: someone may have scrolled, and the browser tells of it only later.
  function catchUp() {
    for (const el of those("[keep-end]")) {
      if (!el.kept || Math.abs(el.scrollTop - el.last) <= 1) continue
      el.away = leftOf(el) > NEAR || goesOn(el)
      el.last = el.scrollTop
      read(el)
    }
  }
  // Only scrolling up leaves the end. More below it, which may come before the browser tells of the last scroll, doesn't.
  root.addEventListener("scroll", ({ target: el }) => {
    const was = el.away
    if (leftOf(el) <= NEAR && !goesOn(el)) el.away = false
    else if (el.scrollTop < el.last) el.away = true
    el.last = el.scrollTop
    if (!el.kept) return
    read(el)
    if (was === el.away) return
    showEnds()
    if (!el.away) atEnd()
  }, true)
  for (const kind of ["wheel", "touchmove"]) root.addEventListener(kind, ({ target }) => {
    const el = target.closest("[keep-end]")
    if (!el) return
    el.moved = performance.now()
    el.pressed = null
  }, { capture: true, passive: true })
  root.addEventListener("click", ({ target }) => {
    const el = target.closest("[keep-end]")
    const row = target.closest(PRESSED)
    if (el && row && el.contains(row)) el.pressed = { row, top: topIn(el, row), at: performance.now() }
  }, true)
  // A button with `end-of`, the id of something with `keep-end`, goes to its end, and is marked `data-now-shown` while there is more below.
  function showEnds() {
    for (const button of those("[end-of]")) {
      const away = Boolean(byId(button.getAttribute("end-of"), button.closest("[of]"))?.away)
      if (button.hasAttribute("data-now-shown") !== away) button.toggleAttribute("data-now-shown", away)
    }
  }
  root.addEventListener("click", ({ target }) => {
    const el = byId(target.closest("[end-of]")?.getAttribute("end-of"), target.closest("[of]"))
    if (el) el.scrollTo({ top: el.scrollHeight, behavior: still.matches ? "auto" : "smooth" })
  })
  root.addEventListener("load", settle, true) // a picture gets its height late
  addEventListener("resize", settle)

  function happened(box, what) {
    let answer
    try {
      answer = plugins.get(box.entry.plugin).ask(question(box.entry, box, { what: "happened", happened: what }))
    } catch (error) {
      return report(box.entry.plugin, error)
    }
    if ("state" in answer) {
      catchUp()
      states.set(box.place, answer.state)
      if (box.isConnected) draw(box)
      settle()
    }
    for (const one of answer.calls ?? []) {
      const why = unversioned(box.entry.plugin, one.to)
      const knows = plugins.get(box.entry.plugin).knows
      const done = why ? Promise.resolve({ ok: false, value: why }) : call(one.to, newer(knows, one.to, one.args), box.scope, one.again)
      done.then((result) => {
        if (result.ok) result = { ...result, answer: older(knows, one.to, result.answer) }
        if (one.then && plugins.has(box.entry.plugin)) happened(box, { name: one.then, ...result })
        else if (!result.ok) setData({ problem: result.value })
      })
    }
  }
  function heard(event, kind) {
    const el = event.target.closest?.(`[on-${kind}]`)
    const box = el?.closest("roam-part")
    if (!box) return
    if (kind === "click") {
      // A link or button in something that can be pressed has its own press, and selecting words in it is none.
      const own = event.target.closest(PRESSED)
      if (own && own !== el && el.contains(own)) return
      if (!el.matches(PRESSED) && !getSelection().isCollapsed) return
    }
    if (kind === "submit" || kind === "contextmenu") event.preventDefault()
    // What was typed is something to do and no text to send, as a list with `takes-send` says. Then Send is a press on its marked button.
    const instead = kind === "submit" && el.querySelector("[takes-send] [aria-selected]")
    if (instead) return instead.click()
    const fields = kind === "submit" ? Object.fromEntries([...new FormData(el)].filter(([, v]) => typeof v === "string")) : {}
    if (kind === "change" && el.type === "file") return
    // What stands before the cursor, for a list of names that fit the word there.
    if (kind === "input" && el.selectionStart != null) fields.before = el.value.slice(0, el.selectionStart)
    happened(box, { name: el.getAttribute(`on-${kind}`), value: el.getAttribute("data-value") ?? String(el.value ?? ""), fields })
  }
  // A dialog tells only itself that it closed, so that is caught on the way down.
  for (const kind of ["click", "contextmenu", "input", "change", "submit", "close", "focusout"]) root.addEventListener(kind, (event) => heard(event, kind), kind === "close")
  root.addEventListener("focusin", (event) => heard(event, "focus"))
  // A button with `focuses`, the id of a field, puts the cursor at the end of it. In the press itself and after the page was drawn,
  // because an iPhone brings its keyboard only then.
  // Which one is asked first, because the drawing can make another button of the one that was pressed.
  let aim = ""
  let aimed = null
  root.addEventListener("click", ({ target }) => {
    aim = target.closest("[focuses]")?.getAttribute("focuses") ?? ""
    aimed = target.closest("[of]")
  }, true)
  root.addEventListener("click", () => {
    const field = byId(aim, aimed)
    if (!field) return
    field.focus({ preventScroll: true })
    field.setSelectionRange?.(field.value.length, field.value.length)
  })

  // An element with `on-leave` is told when the person is done with it: "focus" went elsewhere, a "press" or a "scroll" beside it, or the "keyboard" was put down.
  // Not while something it opened lies over it.
  function left(how, by) {
    for (const el of root.querySelectorAll("[on-leave]")) {
      if (by && el.contains(by) || el.querySelector("dialog[open]")) continue
      if (how === "press" && el.contains(document.activeElement)) document.activeElement.blur()
      happened(el.closest("roam-part"), { name: el.getAttribute("on-leave"), value: how })
    }
  }
  root.addEventListener("focusout", ({ target }) => {
    const el = target.closest("[on-leave]")
    if (el) setTimeout(() => document.hasFocus() && !el.contains(document.activeElement) && left("focus"))
  })
  root.addEventListener("click", ({ target }) => target.isConnected && !target.closest(`${PRESSED}, dialog`) && left("press", target))
  let finger = null
  root.addEventListener("touchstart", ({ touches }) => (finger = touches[0]), { passive: true })
  root.addEventListener("touchmove", ({ target, touches }) => {
    if (!finger || Math.abs(touches[0].clientY - finger.clientY) < 10) return
    finger = null
    left("scroll", target)
  }, { passive: true })
  // A list with `picks` in a form is used from the form's text field: the arrows go through its buttons, Enter and Tab press the marked one,
  // and Escape hides it until the list is drawn again.
  function mark(list, at) {
    for (const [i, el] of list.querySelectorAll("button").entries()) {
      if (i === at) el.setAttribute("aria-selected", "true")
      else el.removeAttribute("aria-selected")
      if (i === at) el.scrollIntoView({ block: "nearest" })
    }
  }
  function move(list, at) {
    list.moved = true
    mark(list, at)
  }
  root.addEventListener("input", ({ target }) => target.form?.querySelectorAll("[picks]").forEach((list) => (list.moved = false)))
  root.addEventListener("mousemove", ({ target }) => {
    const el = target.closest("[picks] button")
    if (el && !el.hasAttribute("aria-selected")) move(el.closest("[picks]"), [...el.closest("[picks]").querySelectorAll("button")].indexOf(el))
  })
  root.addEventListener("keydown", (event) => {
    const list = event.target.form?.querySelector("[picks]:not([hidden])")
    const all = [...(list?.querySelectorAll("button") ?? [])]
    if (!all.length || event.isComposing || event.shiftKey || event.ctrlKey || event.altKey || event.metaKey) return
    const at = all.findIndex((el) => el.hasAttribute("aria-selected"))
    if (event.key === "ArrowDown") move(list, (at + 1) % all.length)
    else if (event.key === "ArrowUp") move(list, (at || all.length) - 1)
    // One for what was typed before is no answer to what stands there now.
    else if (event.key === "Enter" || event.key === "Tab") all[at].closest("[data-now-late]") || all[at].click()
    else if (event.key === "Escape") list.hidden = true
    else return
    event.preventDefault()
    event.stopImmediatePropagation()
  })
  root.addEventListener("keydown", (event) => {
    // Under a finger it is a new line, and Send is beside it. With Alt it goes as a hold on Send does.
    if (event.key !== "Enter" || event.shiftKey || event.isComposing || !event.target.hasAttribute("enter-sends") || matchMedia("(pointer: coarse)").matches) return
    event.preventDefault()
    const held = event.altKey && event.target.form.querySelector("[on-hold]")
    if (held) holds(held)
    else event.target.form.requestSubmit()
  })

  // A button with `on-hold` has a second way: held for a moment, or pressed with the right button. Who leaves it before that does nothing.
  const HOLD = 450
  const holds = (el) => happened(el.closest("roam-part"), { name: el.getAttribute("on-hold") })
  let holding = null
  function letGo() {
    clearTimeout(holding?.timer)
    holding?.el.removeAttribute("data-now-held")
    holding = null
  }
  root.addEventListener("pointerdown", (event) => {
    const el = event.button === 0 && event.target.closest("[on-hold]:not(:disabled)")
    if (!el) return
    el.setAttribute("data-now-held", "")
    let done = false
    const timer = setTimeout(() => {
      done = true
      el.removeAttribute("data-now-held")
      holds(el)
    }, HOLD)
    holding = { el, timer, done: () => done }
  })
  for (const kind of ["pointerup", "pointercancel"]) addEventListener(kind, () => {
    // The press that ends a hold is no press of its own.
    if (holding?.done()) addEventListener("click", (event) => { event.preventDefault(); event.stopImmediatePropagation() }, { capture: true, once: true, signal: AbortSignal.timeout(50) })
    letGo()
  })
  root.addEventListener("pointerout", (event) => holding && event.target === holding.el && !holding.el.contains(event.relatedTarget) && !holding.done() && letGo())
  root.addEventListener("contextmenu", (event) => {
    const el = event.target.closest("[on-hold]:not(:disabled)")
    if (!el) return
    event.preventDefault()
    // A long press on Android tells of both.
    if (holding) return
    holds(el)
  })

  // ---- Files. An element with `takes-files` gets those that are pasted in it, chosen by a file field in it, or dropped on what is around it. Each is sent at once,
  // and the part is told with that name what became of it: `fields` has a `key` for each file, its `name` and `size`, and its `state`, which is sending (with how
  // much of it is there in `sent`, in percent), sent (with what the server calls it in `file`, and `picture` when a browser can show it) or failed (with the reason in `why`).
  function takeFiles(el, files) {
    const { place } = el.closest("roam-part")
    const name = el.getAttribute("takes-files")
    // The part can be drawn anew meanwhile, or be away while its state goes on.
    const last = el.closest("roam-part")
    const tell = (fields) => happened(boxes().find((box) => box.place === place) ?? last, { name, fields })
    for (const file of files) {
      const key = String(crypto.getRandomValues(new Uint32Array(1))[0])
      const base = { key, name: file.name || "file", size: String(file.size) }
      let told = performance.now()
      tell({ ...base, state: "sending", sent: "0" })
      upload(file, (share) => {
        if (share >= 1 || performance.now() - told < 250) return
        told = performance.now()
        tell({ ...base, state: "sending", sent: String(Math.floor(share * 100)) })
      }).then((got) => tell(got.problem ? { ...base, state: "failed", why: got.problem } : { ...base, state: "sent", file: got.file, picture: got.picture ? "yes" : "" }))
    }
  }
  // The nearest one to an element: around it, or else in what is around it.
  function takerFor(target) {
    for (let el = target; el && el !== document; el = el.parentNode) {
      const found = el.matches?.("[takes-files]") ? el : el.querySelector?.("[takes-files]")
      if (found?.checkVisibility()) return found
    }
  }
  root.addEventListener("change", ({ target }) => {
    const el = target.type === "file" && target.closest("[takes-files]")
    if (!el) return
    takeFiles(el, [...target.files])
    target.value = "" // so the same one can be chosen again
  })
  root.addEventListener("paste", (event) => {
    const el = event.target.closest("[takes-files]")
    const files = [...(event.clipboardData?.files ?? [])]
    // Words copied from an office program come with a picture of them.
    if (!el || !files.length || event.clipboardData.getData("text/plain")) return
    event.preventDefault()
    takeFiles(el, files)
  })
  const drops = (event) => event.dataTransfer?.types.includes("Files")
  function dropsOn(el) {
    for (const old of root.querySelectorAll("[data-now-dropping]")) if (old !== el) old.removeAttribute("data-now-dropping")
    if (el && !el.hasAttribute("data-now-dropping")) el.setAttribute("data-now-dropping", "")
  }
  // Without this the browser would leave the page and open the file.
  addEventListener("dragover", (event) => {
    if (!drops(event)) return
    event.preventDefault()
    const el = takerFor(event.target)
    event.dataTransfer.dropEffect = el ? "copy" : "none"
    dropsOn(el)
  })
  addEventListener("dragleave", (event) => event.relatedTarget || dropsOn(null))
  addEventListener("drop", (event) => {
    if (!drops(event)) return
    event.preventDefault()
    dropsOn(null)
    const el = takerFor(event.target)
    // A folder has no type and can't be read as a file.
    if (el) takeFiles(el, [...event.dataTransfer.items].filter((one) => one.kind === "file" && !one.webkitGetAsEntry?.()?.isDirectory).map((one) => one.getAsFile()))
  })

  // A field with `on-write` tells what the person wrote as the text it had before, `was`, and the one it has now. Its part can know of more
  // by then, which came in while a letter was being made.
  function wrote(el) {
    const was = el.told ?? el.getAttribute("value") ?? ""
    if (was === el.value) return
    el.told = el.value
    happened(el.closest("roam-part"), { name: el.getAttribute("on-write"), value: el.value, fields: { was } })
  }
  const writes = ({ target }) => (target.hasAttribute?.("on-write") ? target : null)
  root.addEventListener("compositionstart", (event) => {
    composing = writes(event)
    if (composing) composing.told ??= composing.value
  })
  root.addEventListener("input", (event) => writes(event) && wrote(event.target))
  root.addEventListener("compositionend", (event) => {
    composing = null
    const el = writes(event)
    if (!el) return
    wrote(el)
    refill(el, el.getAttribute("value") ?? "")
  })

  // An element with `on-select` tells which words in it are selected, and "" once none are. Those in it with `data-from` and `data-to` say what they stand for:
  // it gets the `from` of the first one, the `to` of the last one, and the words `before` in the first one.
  let choosing
  document.addEventListener("selectionchange", () => {
    clearTimeout(choosing)
    choosing = setTimeout(() => {
      const chosen = getSelection()
      const range = chosen.rangeCount && !chosen.isCollapsed ? chosen.getRangeAt(0).cloneRange() : null
      const at = (node) => (node.nodeType === 1 ? node : node.parentElement)
      for (const el of root.querySelectorAll("[on-select]")) {
        // Three presses select up to the start of what comes next.
        const inside = range && el.contains(range.startContainer)
        if (inside && !el.contains(range.endContainer)) range.setEndAfter(el.lastElementChild)
        const words = inside ? range.toString().trim() : ""
        const first = words && at(range.startContainer).closest("[data-from]")
        const last = words && at(range.endContainer).closest("[data-to]")
        const now = first && last ? words : ""
        if (now === (el.chosen ?? "") && !now) continue
        el.chosen = now
        const fields = {}
        if (now) {
          const before = document.createRange()
          before.setStart(first, 0)
          before.setEnd(range.startContainer, range.startOffset)
          Object.assign(fields, { from: first.dataset.from, to: last.dataset.to, before: before.toString() })
        }
        happened(el.closest("roam-part"), { name: el.getAttribute("on-select"), value: now, fields })
      }
    }, 250)
  })

  // A field with `on-keys` gives every key, typed text and paste to its part and keeps nothing itself.
  // It holds a mark no one sees, because a phone says nothing when a letter is deleted from an empty field.
  const MARK = "\u200b"
  const keysOf = (target) => (target.hasAttribute?.("on-keys") ? target : null)
  const typed = (el, fields) => happened(el.closest("roam-part"), { name: el.getAttribute("on-keys"), fields })
  const reset = (el) => {
    el.value = MARK
    el.setSelectionRange(1, 1)
  }
  root.addEventListener("focusin", ({ target }) => keysOf(target) && reset(target))
  root.addEventListener("keydown", (event) => {
    const el = keysOf(event.target)
    const { key, ctrlKey: ctrl, altKey: alt, metaKey, shiftKey: shift } = event
    // What the browser does itself: writing with several keys, its own commands, pasting, and copying what is selected.
    if (!el || event.isComposing || metaKey || ["Shift", "Control", "Alt", "Meta", "Dead", "Process", "Unidentified"].includes(key)) return
    const letter = [...key].length === 1
    if (letter && ((!ctrl && !alt) || (ctrl && alt) || key > "~")) return
    if (ctrl && (/^v$/i.test(key) || (/^c$/i.test(key) && (shift || !getSelection().isCollapsed)))) return
    event.preventDefault()
    typed(el, { key, ...(ctrl && { ctrl: "yes" }), ...(alt && { alt: "yes" }), ...(shift && { shift: "yes" }) })
  })
  const written = ({ target, isComposing }) => {
    const el = keysOf(target)
    if (!el || isComposing) return
    const text = el.value
    reset(el)
    typed(el, text.includes(MARK) ? { text: text.replace(MARK, "") } : text ? { text } : { key: "Backspace" })
  }
  root.addEventListener("input", written)
  root.addEventListener("compositionend", ({ target }) => written({ target }))
  root.addEventListener("paste", (event) => {
    const el = keysOf(event.target)
    if (!el) return
    event.preventDefault()
    typed(el, { paste: event.clipboardData.getData("text") })
  })
  // A button for such a field must not take the focus, or a phone hides its keyboard.
  root.addEventListener("pointerdown", (event) => event.target.closest("[keep-focus]") && event.preventDefault())
  root.addEventListener("mousedown", (event) => event.target.closest("[keep-focus]") && event.preventDefault())
  // A press on a label goes to its field, but not at the end of selecting text in it.
  root.addEventListener("click", (event) => {
    if (event.target.closest("label")?.querySelector("[on-keys]") && !getSelection().isCollapsed) event.preventDefault()
  })

  // A phone's keyboard, told to the whole page by `data-keyboard` on its root, so what stands at the foot can make way. It goes by what is seen of the page and
  // not by which field has the focus, because a keyboard can be put down without that. `over` lies over the page, as on an iPhone, which pushes the page up itself.
  // `beside` made the page shorter, as on Android.
  if (window.visualViewport) {
    const view = window.visualViewport
    const touch = matchMedia("(pointer: coarse)")
    const KEYBOARD = 150 // more than a browser's own bar, less than any keyboard
    let width = 0
    let tallest = 0
    const measure = () => {
      const wide = Math.round(view.width * view.scale)
      const height = view.height * view.scale // a page that is zoomed in shows less of itself
      if (wide !== width) tallest = 0
      width = wide
      tallest = Math.max(tallest, height, innerHeight)
      const at = document.documentElement
      const was = at.dataset.keyboard
      const now = touch.matches && height < tallest - KEYBOARD ? (innerHeight < tallest - KEYBOARD ? "beside" : "over") : undefined
      if (now === was) return
      if (now) at.dataset.keyboard = now
      else delete at.dataset.keyboard
      if (was) left("keyboard")
      // Safari pushes the page up only as far as the field needed where it stood, and without what made way it stands lower.
      if (now === "over") setTimeout(() => {
        const box = document.activeElement?.form ?? document.activeElement
        if (box && box !== document.body && box.getBoundingClientRect().bottom > view.offsetTop + view.height + 1) box.scrollIntoView({ block: "end" })
      }, 220)
    }
    measure()
    view.addEventListener("resize", measure)
  }

  // Takes a change to several pieces of data at once and draws each part that uses one of them, once. What says the same as before is no change.
  // An item of a chat is changed where it is, so for that nobody can tell.
  function setData(all) {
    const changes = Object.fromEntries(Object.entries(all).filter(([name, value]) => !(name in data) || /(^|\|)item\//.test(name) || !same(data[name], value)))
    if (!Object.keys(changes).length) return
    catchUp()
    const before = changes.place && JSON.stringify(changes.place) !== JSON.stringify(data.place) ? standing() : null
    Object.assign(data, changes)
    for (const name of gathered()) if (slots.get(name.slice(6))?.some((part) => part.reads?.some((one) => one in changes))) data[name] = changes[name] = gather(name)
    for (const box of boxes()) {
      const changed = (name) => name !== null && scoped(box.scope, name) in changes
      if (box.isConnected && (changed(box.parentNode.getAttribute("from")) || box.entry.reads?.some(changed))) draw(box, false)
    }
    settle()
    if (before?.size) fly(before)
  }

  // Data with an argument is dropped once nothing on the page shows it, so a long visit doesn't keep every folder and file.
  function tidy() {
    const used = new Set([...root.querySelectorAll("roam-slot[from]")].map((slot) => slot.getAttribute("from")))
    for (const el of root.querySelectorAll("iframe[gets]")) for (const name of listed(el, "gets")) used.add(dataOf(el, name))
    for (const name of asked) {
      if ((name.split("/").length < 3 && !/^(access|doing)\//.test(name)) || used.has(name)) continue
      asked.delete(name)
      delete data[name]
    }
  }

  return {
    // What is worth keeping over a reload: all but what only says that something lies over the page.
    states() {
      const over = new Set(layers().map((layer) => layer.closest("roam-part").place))
      return [...states].filter(([place]) => !over.has(place))
    },
    views: () => views,
    // Does what a command does. Answers false when that can't be done here.
    run(id) {
      const el = elementFor([id])
      el?.click()
      return Boolean(el)
    },
    go,
    // The states of parts that keep theirs for good.
    kept: () => [...states].filter(([place]) => byName.get(place.split("/").slice(-2).join("/"))?.kept),
    tidy,
    setData,
    // The conversations that slots with `of` show.
    scopes: () => [...new Set([...root.querySelectorAll("[of]")].map(scopeOf))],
    // Whether the person sees the end of the element with this id, and going to it. What isn't on the page has no end to miss.
    isAtEnd: (id) => !byId(id, null)?.away,
    toEnd(id, scope) {
      const around = scope ? root.querySelector(`[of="${CSS.escape(scope)}"]`) : null
      const el = scope && !around ? null : byId(id, around)
      if (!el) return
      el.away = false
      toEnd(el)
      showEnds()
    },
    // Puts new code in: a list of { name, version, code }, where the code can be the error that came of making it. Each must first draw every one of its parts that is on the page now.
    // When one can't, its old code stays.
    async swap(list) {
      for (const { name, version, code } of list) {
        try {
          if (code instanceof Error) throw code
          const ask = load(code)
          const { parts = [], commands = [], roam: knows } = ask({ what: "parts" })
          if (knows > today()) throw new Error(`${name} was built with version ${knows} of Roam's libraries, but this Roam has version ${today()}`)
          for (const part of parts) Object.assign(part, { plugin: name, knows })
          for (const box of boxes()) {
            const part = box.entry.plugin === name && parts.find((p) => p.name === box.entry.name)
            if (part) ask(question(part, box, { what: "draw" }))
          }
          plugins.set(name, { ask, version, parts, commands, knows })
        } catch (error) {
          report(name, error)
        }
      }
      const before = String(data.slots)
      arrange()
      const now = data.slots
      for (const name of gathered()) data[name] = gather(name)
      fill(root)
      for (const box of boxes()) if (box.entry.reads?.some((name) => name.startsWith("parts/"))) draw(box)
      if (String(now) === before) return settle()
      delete data.slots // so that it counts as another one
      setData({ slots: now })
    },
    remove(name) {
      plugins.delete(name)
    },
    // Lets one part tell another something, as if it happened there. A part that replaces the named one hears it in its place.
    // The one for the same conversation comes first.
    tell(part, what, scope = "") {
      const all = boxes().filter((box) => box.entry.full === part || box.entry.replaces === part)
      const box = all.find((box) => box.scope === scope) ?? all[0]
      if (box) happened(box, what)
      return Boolean(box)
    },
    // Whether a plugin that was built with a version before this one reads a piece of data.
    older: (name, version) => [...plugins.values()].some((p) => p.knows < version && p.parts.some((part) => part.reads?.includes(name))),
    has: (part, scope = "") => boxes().some((box) => box.scope === scope && (box.entry.full === part || box.entry.replaces === part)),
    // Scrolls to one item of the chat, as soon as it is drawn.
    reveal(key) {
      revealing = key
      settle()
    },
    // What each part of a plugin looks like on the page now, without what others drew in it: { "part": html or null }.
    drawn(plugin) {
      const out = {}
      for (const { name } of plugins.get(plugin)?.parts ?? []) {
        const copy = boxes().find((box) => box.entry.plugin === plugin && box.entry.name === name)?.cloneNode(true)
        for (const el of copy?.querySelectorAll("roam-slot, style, svg") ?? []) el.replaceChildren()
        out[name] = copy ? copy.innerHTML.trim() : null
      }
      return out
    },
    saveFile,
    // The page goes away, and with it all that is open in its frames.
    leave: () => [...frames.keys()].forEach(endFrame),
    // The data in use whose name starts like this.
    knows: (name) => data[name] != null,
    names: (start) => [...asked].filter((name) => name.startsWith(start)),
    // Drops what was asked with an argument, such as a folder.
    forgetPlaces() {
      for (const name of asked) {
        if (name.split("/").length < 3) continue
        asked.delete(name)
        delete data[name]
      }
    },
    forget(start) {
      for (const name of Object.keys(data)) if (name.startsWith(start)) delete data[name]
    },
  }
}
