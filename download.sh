#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# Pass the helper path through the environment so the shell hook can quote it safely.
export YTDLP_IPHONE_HELPER="$SCRIPT_DIR/iphone_compatible.py"

# Try the original audio first, then fall back when it isn't identified/available.
# Apply the audio filter only to combined formats and audio-only streams.
# Within each pass, keep the existing size/quality preferences:
#  1) best single file <500M
#  2) video <450M (<=1080p) + audio <50M
#  3) fallback to 720p (usually well under 500M)
# Exclude known oversized fallback streams before --max-filesize aborts a download.
format_choices() {
  local audio_filter="${1:-}"
  local format="best${audio_filter}[filesize<500M]"
  format="$format/bestvideo[filesize<450M][height<=1080]+bestaudio${audio_filter}[filesize<50M]"
  format="$format/bestvideo[height<=720][filesize<=?500M]+bestaudio${audio_filter}[filesize<=?500M]"
  format="$format/best${audio_filter}[height<=720][filesize<=?500M]"
  format="$format/best${audio_filter}[filesize<=?500M]"
  printf '%s' "$format"
}

FORMAT="$(format_choices '[format_note~="(?i)\boriginal\b"]')/$(format_choices)"

# Keep the two cookie sources mutually exclusive. Combining them would
# export the whole browser cookie jar to disk. Pace signed-in downloads.
COOKIES_FILE="$SCRIPT_DIR/cookies.txt"
AUTH_ARGS=()
if [[ -n ${YTDLP_COOKIES_FROM_BROWSER:-} ]]; then
  AUTH_ARGS=(--ignore-config --cookies-from-browser "$YTDLP_COOKIES_FROM_BROWSER" -t sleep)
elif [[ -f "$COOKIES_FILE" ]]; then
  AUTH_ARGS=(--cookies "$COOKIES_FILE" -t sleep)
fi

# A public embed can still play when the default players ask guests to sign in.
# Limit the extra requests and the one retry to a single anonymous YouTube video.
single_video='^https?://(youtu\.be/|(www\.|m\.|music\.)?youtube\.com/(watch\?|shorts/|live/|embed/))'
PLAYER_ARGS=()
retry_guest=false
if [[ ${#AUTH_ARGS[@]} == 0 && $# == 1 && $1 =~ $single_video && $1 != *list=* ]]; then
  PLAYER_ARGS=(--extractor-args 'youtube:player_client=default,web_embedded')
  retry_guest=true
fi

if (( $# )); then
  YT_INPUT=(-- "$@")
else
  YT_INPUT=(-a list.txt)
fi

download() {
  yt-dlp \
    "${AUTH_ARGS[@]}" \
    "${PLAYER_ARGS[@]}" \
    -f "$FORMAT" \
    --format-sort 'lang,vcodec:h264,acodec:aac,hdr:sdr' \
    --merge-output-format mp4 \
    --remux-video mp4 \
    --exec 'after_move:python3 "$YTDLP_IPHONE_HELPER" %(filepath)q' \
    --max-filesize 500M \
    -o "ytdlp_%(channel_id)s_%(id)s.%(ext)s" \
    "${YT_INPUT[@]}"
}

# Forward diagnostics without saving potentially sensitive output to a log.
report_errors() {
  local line
  while IFS= read -r line || [[ -n $line ]]; do
    printf '%s\n' "$line" >&2
    if [[ $line == *"[youtube]"*"Sign in to confirm you"*"not a bot"* ]]; then
      echo bot
    fi
  done
}

for attempt in 1 2; do
  # Keep download progress on stdout (fd 3) and capture only the bot marker.
  { bot_check=$(download 2>&1 >&3 | report_errors); } 3>&1 && break
  status=$?
  if [[ -z $bot_check ]]; then
    exit "$status"
  fi

  if [[ -n ${YTDLP_COOKIES_FROM_BROWSER:-} ]]; then
    echo "Check that the selected browser profile is signed in to YouTube, or try a fresh cookies.txt export." >&2
  elif (( ${#AUTH_ARGS[@]} )); then
    echo "Refresh cookies.txt or retry with ./run.sh --cookies-from-browser chrome URL using a signed-in profile." >&2
  elif [[ $attempt == 1 && $retry_guest == true ]]; then
    echo "YouTube requested sign-in. Waiting 60 seconds before one anonymous retry." >&2
    sleep 60
    continue
  else
    echo "Sign in to YouTube and retry with ./run.sh --cookies-from-browser chrome URL (replace chrome with your browser), or export cookies.txt for Docker." >&2
  fi
  echo 'See "YouTube bot check" in README.md.' >&2
  exit "$status"
done

rm -f -- ytdlp_*.part
