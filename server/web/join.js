// Opens an invite (#ID.SECRET) or a device link (#.SECRET).
const [id, secret = ""] = location.hash.slice(1).split(".")
const form = document.querySelector("form")
const problem = document.querySelector("[role=alert]")

async function join(name) {
  problem.textContent = ""
  const res = await fetch("/api/join", { method: "POST", headers: { "X-Roam": "1", "Content-Type": "application/json" }, body: JSON.stringify({ id, secret, name }) }).catch(() => null)
  if (res?.ok) return location.replace("/")
  problem.textContent = (await res?.text()) || "The server can't be reached."
}

form.onsubmit = (event) => {
  event.preventDefault()
  join(form.elements.name.value)
}
// Only a new person is asked for a name.
if (!id || (await fetch("/api/version").catch(() => null))?.ok) join("")
else form.hidden = false
