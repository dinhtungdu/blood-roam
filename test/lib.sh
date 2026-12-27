# What the tests need and Linux and macOS do in different ways. macOS has bash 3.2.

# Bash 3.2 takes the {a,b} of quoted JSON in "$(...)" apart.
set +B

# The rights of a file, as 600.
rights() { python3 -c 'import os,sys; print("%o" % (os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }
# change FILE SCRIPT changes a file with sed.
change() { sed "$2" "$1" > "$1.new"; mv "$1.new" "$1"; }
# How many lines come in, without the spaces macOS puts before the number.
lines() { wc -l | tr -d ' '; }
# soon SECONDS COMMAND waits until a command works, for what takes longer on a busy computer. The check after it says what is wrong.
soon() { local until=$((SECONDS + $1)); shift; until "$@" 2> /dev/null; do [ $SECONDS -lt $until ] || return 0; sleep 0.2; done; }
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
