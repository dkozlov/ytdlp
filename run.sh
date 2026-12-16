#!/usr/bin/env bash
set -euo pipefail

if [[ ${1:-} == --cookies-from-browser ]]; then
  if [[ -z ${2:-} || $2 == -* || $2 == *://* ]]; then
    echo "Usage: ./run.sh --cookies-from-browser BROWSER[:PROFILE] [URL ...]" >&2
    exit 2
  fi
  export YTDLP_COOKIES_FROM_BROWSER="$2"
  shift 2
fi

# A quoted argument can contain several URLs. Split only on whitespace,
# never on wildcards in URLs or spaces in the browser profile above.
set -f
URLS=()
for arg in "$@"; do
  for url in $arg; do
    URLS+=("$url")
  done
done

if [[ -n ${YTDLP_COOKIES_FROM_BROWSER:-} ]]; then
  # The browser and its OS keyring are only available on the host.
  for tool in python3 ffmpeg ffprobe; do
    if ! command -v "$tool" >/dev/null; then
      echo "Browser sign-in requires $tool on the host. Install it or use cookies.txt with Docker (see README.md)." >&2
      exit 1
    fi
  done
  if ! command -v yt-dlp >/dev/null; then
    venv="${XDG_CACHE_HOME:-$HOME/.cache}/ytdlp/venv"
    if [[ ! -x "$venv/bin/python" ]]; then
      python3 -m venv "$venv"
    fi
    "$venv/bin/python" -m pip install -U 'yt-dlp[default,deno,secretstorage]'
    export PATH="$venv/bin:$PATH"
  fi
  exec bash "$(dirname -- "${BASH_SOURCE[0]}")/download.sh" "${URLS[@]}"
fi

if ! command -v docker &>/dev/null; then
  echo "Docker not found. Installing..."
  sudo curl -fsSL https://get.docker.com | sudo sh
  sudo usermod -aG docker "$USER"
  echo "Docker installed. Added $USER to docker group."
  echo "Continuing with sudo for this run..."
fi

DOCKER=docker
if ! docker info &>/dev/null; then
  DOCKER="sudo docker"
fi

$DOCKER run --rm --init \
  -e HOST_UID="$(id -u)" \
  -e HOST_GID="$(id -g)" \
  -v "$(pwd)":/work \
  -w /work \
  python:3 \
  bash -c '
    apt-get update -y && apt-get install -y --no-install-recommends ffmpeg
    groupadd -g "$HOST_GID" hostuser 2>/dev/null
    useradd -u "$HOST_UID" -g "$HOST_GID" -d /work -s /bin/bash hostuser 2>/dev/null
    runuser -u hostuser -- bash -c "
      export HOME=/work PATH=/work/.local/bin:\$PATH
      pip install -U \"yt-dlp[default,deno]\"
      bash ./download.sh \"\$@\"
    " _ "$@"
  ' _ "${URLS[@]}"
