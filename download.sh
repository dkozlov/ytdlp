#!/usr/bin/env bash
set -euxo pipefail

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

if [ $# -gt 0 ]; then
  YT_INPUT=("$@")
else
  YT_INPUT=(-a list.txt)
fi

# YouTube may refuse with "Sign in to confirm you're not a bot" when it
# distrusts this IP address. Cookies from a signed-in session get past that
# check (see README). yt-dlp rewrites the file with the session's latest
# cookies after each run, even if YouTube signed the session out. While
# signed in, pace requests as yt-dlp recommends so the account is less likely
# to be blocked.
COOKIES_FILE="$SCRIPT_DIR/cookies.txt"
AUTH_ARGS=()
if [ -f "$COOKIES_FILE" ]; then
  AUTH_ARGS=(--cookies "$COOKIES_FILE" -t sleep)
fi

status=0
yt-dlp \
  "${AUTH_ARGS[@]}" \
  -f "$FORMAT" \
  --format-sort 'lang,vcodec:h264,acodec:aac,hdr:sdr' \
  --merge-output-format mp4 \
  --remux-video mp4 \
  --exec 'after_move:python3 "$YTDLP_IPHONE_HELPER" %(filepath)q' \
  --max-filesize 500M \
  -o "ytdlp_%(channel_id)s_%(id)s.%(ext)s" \
  "${YT_INPUT[@]}" || status=$?

if [ "$status" -ne 0 ]; then
  if [ -f "$COOKIES_FILE" ]; then
    echo "If YouTube still asked you to confirm you're not a bot, cookies.txt may be signed out: export it again. See \"YouTube bot check\" in README.md." >&2
  else
    echo "If YouTube asked you to confirm you're not a bot, save YouTube cookies as cookies.txt next to download.sh. See \"YouTube bot check\" in README.md." >&2
  fi
  exit "$status"
fi

rm -rf ytdlp_*.part
