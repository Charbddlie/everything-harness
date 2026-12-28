#!/usr/bin/env bash
set -euo pipefail

# Check whether the current gsub session on cpu20 (~/.gsub_session, 12h TTL) is valid.
# If expired or missing, automatically log in on cpu20 via gsub's unix socket.
#
# Credentials are read from ./key.env (KEY=VALUE lines, chmod 600).
# Environment variables GSUB_USER / GSUB_PASS override the file.
# The password is sent to cpu20 over ssh stdin, never on a command line.

if ssh cpu20 "gsub whoami" >/dev/null 2>&1; then
  ssh cpu20 "gsub whoami"
  exit 0
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CRED_FILE="${GSUB_CRED_FILE:-$SCRIPT_DIR/key.env}"

read_cred() {  # read_cred KEY -> value from CRED_FILE (no shell evaluation)
  [[ -r "$CRED_FILE" ]] || return 0
  sed -n "s/^$1=//p" "$CRED_FILE" | tail -n 1
}

USER_NAME="${GSUB_USER:-$(read_cred GSUB_USER)}"
PASSWORD="${GSUB_PASS:-$(read_cred GSUB_PASS)}"
USER_NAME="${USER_NAME:-jingwen}"

if [[ -z "$PASSWORD" ]]; then
  echo "Error: no gsub password. Put GSUB_PASS=... in $CRED_FILE (chmod 600) or export GSUB_PASS." >&2
  exit 1
fi

read -r -d '' REMOTE_PY <<'PY' || true
import json, os, socket, sys

user = sys.stdin.readline().rstrip("\n")
password = sys.stdin.readline().rstrip("\n")

sock_path = "/run/gsub/gsub.sock"
tok_path = os.path.expanduser("~/.gsub_session")
req = {"op": "login", "user": user, "password": password}

s = socket.socket(socket.AF_UNIX)
s.settimeout(30)
s.connect(sock_path)
s.sendall((json.dumps(req) + "\n").encode())
buf = b""
while not buf.endswith(b"\n"):
    ch = s.recv(1 << 16)
    if not ch:
        break
    buf += ch
resp = json.loads(buf.decode())
if not resp.get("ok"):
    sys.exit("gsub login failed: " + str(resp.get("error", "")))

fd = os.open(tok_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
os.write(fd, resp["token"].encode())
os.close(fd)
print(f"gsub login succeeded: {resp['user']} (valid for 12h)")
PY

echo "gsub session missing or expired on cpu20; logging in as $USER_NAME..."
printf '%s\n%s\n' "$USER_NAME" "$PASSWORD" | ssh cpu20 "python3 -I -c $(printf '%q' "$REMOTE_PY")"

ssh cpu20 "gsub whoami"
