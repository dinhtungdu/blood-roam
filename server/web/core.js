// The page's core. It knows nothing about chats or sessions: plugins draw everything, in slots.
// A plugin's code is WebAssembly built from Blood. It keeps nothing itself, so the core can swap it while the page is open.

const encoder = new TextEncoder()
const decoder = new TextDecoder()

// Turns a build into a function that asks it something. A crash can leave its memory broken, so the next call gets a fresh copy.
async function load(bytes) {
  const code = await WebAssembly.compile(bytes)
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

// What the person sees of these is a property, which stops following the attribute once they touched the field.
function follow(el, name, value) {
  if (name === "value" && el.value !== undefined && el.value !== value) el.value = value ?? ""
  if (name === "selected") el.selected = value !== null
  if (name === "checked") el.checked = value !== null
}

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
    const kept = (name) => name === "open" && (o.nodeName === "DETAILS" || o.nodeName === "DIALOG")
    for (const { name } of [...o.attributes]) {
      if (n.hasAttribute(name) || kept(name)) continue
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

const DEEPEST = 60 // boxes inside each other. More than this means a part draws itself.

// `call(to, args)` does what a part asks for outside it and answers { ok, answer } or { ok: false, value }.
// `need(name)` is asked once for data that a part reads and the page doesn't have yet.
// `report(plugin, error)` tells the server what broke, so the agent can read it.
// `older(version, name, value)` turns something Roam gives into what it was in an older version, and `newer` what an older plugin asks into today's.
export function createPage(root, { call, need, report, saved, version: today, older, newer }) {
  const plugins = new Map() // name -> { ask, version, parts, knows }
  const states = new Map(saved) // place of a part -> its state. It outlives the part's code.
  const data = {}
  const asked = new Set()
  let slots = new Map() // name of a slot -> its parts in order
  let byName = new Map() // "plugin/part" -> the part

  // Leaves out the parts another plugin replaces. A replacement stands where the replaced part did.
  function arrange() {
    const all = [...plugins].flatMap(([plugin, p]) => p.parts.map((part) => ({ ...part, plugin, full: `${plugin}/${part.name}` })))
    byName = new Map(all.map((p) => [p.full, p]))
    const replaced = new Set(all.filter((p) => p.replaces !== p.full && byName.has(p.replaces)).map((p) => p.replaces))
    const place = (p) => byName.get(p.replaces) ?? p
    const kept = all.filter((p) => !replaced.has(p.full)).sort((a, b) => place(a).order - place(b).order || (a.full < b.full ? -1 : 1))
    slots = Map.groupBy(kept, (p) => place(p).slot)
  }

  // "part:plugin/part" is that very part, also when it is replaced.
  function partsIn(names) {
    for (const name of names.split(" ")) {
      const parts = name.startsWith("part:") ? [byName.get(name.slice(5))].filter(Boolean) : slots.get(name)
      if (parts?.length) return parts
    }
    return []
  }

  // Another plugin can be a newer version by now, so whoever uses it says which one it was made for: "notes@1/list".
  const OWN_DATA = ["roam", "item", "access"]
  function unversioned(plugin, name) {
    const [who, method] = name.split("/")
    return method && who !== plugin && !who.includes("@") && !OWN_DATA.includes(who) ? `${plugin} has to say which version of ${who} it was made for, as in "${who}@1/${method}"` : ""
  }

  function want(name) {
    if (name in data || asked.has(name)) return
    asked.add(name)
    need(name)
  }

  function givenTo(box) {
    const slot = box.parentNode
    const from = slot.getAttribute("from")
    if (from) {
      const owner = slot.closest("roam-part")?.entry.plugin
      const why = owner && unversioned(owner, from)
      if (why) throw new Error(why)
      want(from)
      return data[from] ?? null
    }
    const text = slot.getAttribute("given") || "null"
    // A part that draws around the one it replaces hands on what it got itself, perhaps in the shape of an older Roam.
    const outer = slot.closest("roam-part")
    return outer?.told && slot.getAttribute("name").startsWith("part:") && text === outer.told ? outer.given : JSON.parse(text)
  }

  // What a part gets, as the version of Roam that its code was built with knows it.
  const as = (part, name, value) => older(part.knows, name, value)


  function question(part, box, rest) {
    for (const name of part.reads ?? []) {
      const why = unversioned(box.entry.plugin, name)
      if (why) throw new Error(why)
      want(name)
    }
    const known = (part.reads ?? []).filter((name) => name in data)
    const slot = box.parentNode
    const given = as(part, slot.getAttribute("from") ?? `given/${slot.getAttribute("name")}`, box.given)
    box.told = given === box.given ? null : JSON.stringify(given)
    return { part: part.name, given, data: Object.fromEntries(known.map((name) => [name, as(part, name, data[name])])), state: states.get(box.place) ?? null, ...rest }
  }

  function draw(box) {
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
    morph(box, next.content)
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
      return box
    })
    for (const [i, box] of boxes.entries()) if (slot.children[i] !== box) slot.insertBefore(box, slot.children[i] ?? null)
    while (slot.children.length > boxes.length) slot.lastChild.remove()
    const given = `${slot.getAttribute("given")} ${slot.getAttribute("from")}`
    for (const box of boxes) {
      const seen = `${plugins.get(box.entry.plugin).version} ${given}`
      if (box.seen === seen) for (const inner of box.querySelectorAll("roam-slot")) inner.closest("roam-part") === box && fill(inner)
      else {
        box.seen = seen
        draw(box)
      }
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
    slot.closest("[keep-end]").away = true
    el.scrollIntoView({ block: "center" })
    el.animate([{ background: "var(--semantic-color-background-fill-secondary)" }, { background: "transparent" }], 2500)
  }

  // What only the browser can do once everything is drawn.
  function settle() {
    if (revealing) reveal()
    for (const dialog of root.querySelectorAll("dialog")) {
      // One in a hidden place would block the page without being seen.
      let around = dialog.parentElement
      while (getComputedStyle(around).display === "contents") around = around.parentElement
      if (around.checkVisibility() !== dialog.open) dialog.open ? dialog.close() : dialog.showModal()
    }
    for (const el of root.querySelectorAll("[keep-end]")) if (!el.away) el.scrollTop = el.scrollHeight
    // Once, when it comes. On a phone that would only bring up the keyboard.
    // The open tab stays in sight when there are more than fit.
    for (const tabs of root.querySelectorAll(".tabs")) {
      const open = tabs.querySelector("[aria-current]")
      if (open && tabs.shown !== open) open.scrollIntoView({ block: "nearest", inline: "nearest" })
      tabs.shown = open
    }
    for (const list of root.querySelectorAll("[picks]")) if (!list.querySelector("[aria-selected]")) mark(list, 0)
    for (const el of root.querySelectorAll("[autofocus]")) {
      if (!el.greeted && !matchMedia("(pointer: coarse)").matches) el.focus()
      el.greeted = true
    }
    for (const el of root.querySelectorAll("[on-size]")) {
      if (el.sized !== undefined) continue
      el.sized = ""
      sizes.observe(el)
    }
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
  // Only scrolling up leaves the end. More below it, which may come before the browser tells of the last scroll, doesn't.
  root.addEventListener("scroll", ({ target: el }) => {
    if (el.scrollHeight - el.scrollTop - el.clientHeight <= 80) el.away = false
    else if (el.scrollTop < el.last) el.away = true
    el.last = el.scrollTop
  }, true)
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
      states.set(box.place, answer.state)
      if (box.isConnected) draw(box)
      settle()
    }
    for (const one of answer.calls ?? []) {
      const why = unversioned(box.entry.plugin, one.to)
      const knows = plugins.get(box.entry.plugin).knows
      const done = why ? Promise.resolve({ ok: false, value: why }) : call(one.to, newer(knows, one.to, one.args))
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
    if (kind === "submit") event.preventDefault()
    const fields = kind === "submit" ? Object.fromEntries([...new FormData(el)].filter(([, v]) => typeof v === "string")) : {}
    happened(box, { name: el.getAttribute(`on-${kind}`), value: el.getAttribute("data-value") ?? String(el.value ?? ""), fields })
  }
  // A dialog tells only itself that it closed, so that is caught on the way down.
  for (const kind of ["click", "input", "change", "submit", "close"]) root.addEventListener(kind, (event) => heard(event, kind), kind === "close")
  // A list with `picks` in a form is used from the form's text field: the arrows go through its buttons, Enter and Tab press the marked one,
  // and Escape hides it until the list is drawn again.
  function mark(list, at) {
    for (const [i, el] of list.querySelectorAll("button").entries()) {
      if (i === at) el.setAttribute("aria-selected", "true")
      else el.removeAttribute("aria-selected")
      if (i === at) el.scrollIntoView({ block: "nearest" })
    }
  }
  root.addEventListener("mousemove", ({ target }) => {
    const el = target.closest("[picks] button")
    if (el && !el.hasAttribute("aria-selected")) mark(el.closest("[picks]"), [...el.closest("[picks]").querySelectorAll("button")].indexOf(el))
  })
  root.addEventListener("keydown", (event) => {
    const list = event.target.form?.querySelector("[picks]:not([hidden])")
    const all = [...(list?.querySelectorAll("button") ?? [])]
    if (!all.length || event.isComposing || event.shiftKey || event.ctrlKey || event.altKey || event.metaKey) return
    const at = all.findIndex((el) => el.hasAttribute("aria-selected"))
    if (event.key === "ArrowDown") mark(list, (at + 1) % all.length)
    else if (event.key === "ArrowUp") mark(list, (at || all.length) - 1)
    else if (event.key === "Enter" || event.key === "Tab") all[at].click()
    else if (event.key === "Escape") list.hidden = true
    else return
    event.preventDefault()
    event.stopImmediatePropagation()
  })
  root.addEventListener("keydown", (event) => {
    if (event.key !== "Enter" || event.shiftKey || event.isComposing || !event.target.hasAttribute("enter-sends")) return
    event.preventDefault()
    event.target.form.requestSubmit()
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

  // Takes a change to several pieces of data at once and draws each part that uses one of them, once.
  function setData(changes) {
    Object.assign(data, changes)
    for (const box of boxes()) {
      if (box.isConnected && (box.parentNode.getAttribute("from") in changes || box.entry.reads?.some((name) => name in changes))) draw(box)
    }
    settle()
  }

  // Data with an argument is dropped once nothing on the page shows it, so a long visit doesn't keep every folder and file.
  function tidy() {
    const used = new Set([...root.querySelectorAll("roam-slot[from]")].map((slot) => slot.getAttribute("from")))
    for (const name of asked) {
      if ((name.split("/").length < 3 && !name.startsWith("access/")) || used.has(name)) continue
      asked.delete(name)
      delete data[name]
    }
  }

  return {
    states,
    tidy,
    setData,
    // Puts new code in: a list of { name, version, bytes }. Each must first draw every one of its parts that is on the page now.
    // When one can't, its old code stays.
    async swap(list) {
      for (const { name, version, bytes } of list) {
        try {
          const ask = await load(bytes)
          const { parts = [], roam: knows } = ask({ what: "parts" })
          if (knows > today()) throw new Error(`${name} was built with version ${knows} of Roam's libraries, but this Roam has version ${today()}`)
          for (const part of parts) Object.assign(part, { plugin: name, knows })
          for (const box of boxes()) {
            const part = box.entry.plugin === name && parts.find((p) => p.name === box.entry.name)
            if (part) ask(question(part, box, { what: "draw" }))
          }
          plugins.set(name, { ask, version, parts, knows })
        } catch (error) {
          report(name, error)
        }
      }
      arrange()
      fill(root)
      settle()
    },
    remove(name) {
      plugins.delete(name)
    },
    // Lets one part tell another something, as if it happened there. A part that replaces the named one hears it in its place.
    tell(part, what) {
      const box = boxes().find((box) => box.entry.full === part || box.entry.replaces === part)
      if (box) happened(box, what)
      return Boolean(box)
    },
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
    // The data in use whose name starts like this.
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
