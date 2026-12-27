# What the tests need and Linux and macOS do in different ways. macOS has bash 3.2.

# Bash 3.2 takes the {a,b} of quoted JSON in "$(...)" apart.
set +B
# An agent of a Roam may run this, and then `plugin ask` would ask as that agent.
unset ROAM_CONVERSATION

# A port nobody uses, below the ones the system gives out by itself.
free_port() {
  python3 - <<'PY'
import random, socket
while True:
    port = random.randrange(10000, 30000)
    with socket.socket() as s:
        try:
            s.bind(("127.0.0.1", port))
        except OSError:
            continue
    print(port)
    break
PY
}
# Every run has its own ports, so several can run at once. The port is also in the names of what a test starts and looks for.
port=$(free_port); model_port=$(free_port)

# The rights of a file, as 600.
rights() { python3 -c 'import os,sys; print("%o" % (os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }
# change FILE SCRIPT changes a file with sed.
change() { sed "$2" "$1" > "$1.new"; mv "$1.new" "$1"; }
# How many lines come in, without the spaces macOS puts before the number.
lines() { wc -l | tr -d ' '; }
# soon SECONDS COMMAND waits until a command works. The check after it says what is wrong.
soon() { local until=$((SECONDS + $1)); shift; until "$@" > /dev/null 2>&1; do [ $SECONDS -lt $until ] || return 0; sleep 0.1; done; }
# comes COMMAND TEXT WHAT is `want` for what still has to happen: it runs the command again and again, for a minute at most.
comes() {
  local got until=$((SECONDS + 60))
  while :; do
    got=$(eval "$1" 2> /dev/null || true)
    [[ $got != *"$2"* ]] || return 0
    [ $SECONDS -lt $until ] || break
    sleep 0.1
  done
  want "$got" "$2" "$3"
}
listens() { (: <> "/dev/tcp/127.0.0.1/$1"); }
# up PORT waits until a program listens there.
up() { soon 60 listens "$1"; listens "$1" 2> /dev/null || { echo "FAIL: nothing listens at port $1"; exit 1; }; }
gone() { ! kill -0 "$1"; }
# Ends every program in the session of the system that a program leads.
end_session() {
  python3 - "$1" <<'PY'
import os, signal, subprocess, sys
found = 0
for pid in map(int, subprocess.run(["ps", "-A", "-o", "pid="], capture_output=True, text=True).stdout.split()):
    try:
        if os.getsid(pid) == int(sys.argv[1]):
            os.kill(pid, signal.SIGKILL)
            found += 1
    except OSError:
        pass
sys.exit(found == 0)
PY
}
