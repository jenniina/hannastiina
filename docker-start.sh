#!/bin/bash

set -euo pipefail
umask 077

KEY_DIR=$(mktemp -d)
KEY_FILE="$KEY_DIR/hannastiina_dsa"

SSH_PID=""
APP_PID=""

cleanup() {
  if [ -n "$APP_PID" ]; then
    kill "$APP_PID" 2>/dev/null || true
  fi

  if [ -n "$SSH_PID" ]; then
    kill "$SSH_PID" 2>/dev/null || true
  fi

  wait 2>/dev/null || true
  rm -rf "$KEY_DIR"
}

trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

# Prepare SSH private key
cp /secrets/ssh/hannastiina_dsa "$KEY_FILE"
chmod 600 "$KEY_FILE"

echo "Establishing SSH tunnel to XetNET..."



node -e 'fetch("https://api4.ipify.org", {
  signal: AbortSignal.timeout(10000)
})
.then(r => r.text())
.then(ip => console.log("Outgoing public IP:", ip))
.catch(err => console.error("Internet connectivity failed:", err.message))'



ssh -N -T \
  -i "$KEY_FILE" \
  -o IdentitiesOnly=yes \
  -o BatchMode=yes \
  -o StrictHostKeyChecking=yes \
  -o UserKnownHostsFile=/etc/ssh/xetnet_known_hosts \
  -o ExitOnForwardFailure=yes \
  -o ConnectTimeout=45 \
  -o ServerAliveInterval=30 \
  -o ServerAliveCountMax=3 \
  -L 127.0.0.1:3307:localhost:3306 \
  jenniina@jenniina.fi &

SSH_PID=$!

# Wait for the local tunnel port
for ((i=0; i<60; i++)); do
  if ! kill -0 "$SSH_PID" 2>/dev/null; then
    echo "SSH tunnel failed to start."
    exit 1
  fi

  if nc -z -w 1 127.0.0.1 3307; then
    break
  fi

  sleep 1
done

if ! nc -z -w 1 127.0.0.1 3307; then
  echo "SSH tunnel startup timed out."
  exit 1
fi

echo "SSH tunnel is listening on port 3307."
echo "Starting Node.js application..."

node build/app.js &
APP_PID=$!

# Exit if either process stops so Cloud Run can replace the instance.
wait -n "$SSH_PID" "$APP_PID" || true

echo "SSH tunnel or Node.js process stopped."
exit 1