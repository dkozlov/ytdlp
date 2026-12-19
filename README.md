# ytdlp

Download videos with [yt-dlp](https://github.com/yt-dlp/yt-dlp) and optionally upload them to an FTP server. Downloads run in Docker by default.

## Prerequisites

- Docker (auto-installed by `run.sh` if missing) for the default workflow
- For [browser sign-in](#youtube-bot-check), Python 3, ffmpeg and ffprobe on the host

## Usage

### Download videos

Pass URLs directly:

```bash
./run.sh https://youtube.com/watch?v=VIDEO_ID
```

Pass multiple URLs (quote to protect `&` from the shell):

```bash
./run.sh 'https://youtube.com/watch?v=aaa https://youtube.com/watch?v=bbb&t=3s'
```

Or list them in `list.txt` (one per line) and run with no arguments:

```bash
./run.sh
```

Videos are saved to the current directory as `ytdlp_<channel_id>_<video_id>.mp4`.

### Format selection

Prefers formats whose audio is marked **original** by the source (including
YouTube), in any language, before falling back to other audio. Within each pass:

1. Best single file < 500 MB
2. Video < 450 MB (up to 1080p) + audio < 50 MB
3. Fallback to 720p

The existing 500 MB download limit still applies. Original audio may take
priority over a higher-quality dubbed version. If the source does not identify
or provide an original track that matches these choices, the usual format
fallbacks are used; these can contain translated audio.

Format sorting keeps the extractor's language preference first, then prefers
H.264 video, AAC audio, and SDR to reduce conversion work. See yt-dlp's
[format sorting documentation](https://github.com/yt-dlp/yt-dlp#sorting-formats).

### iPhone playback

Downloads are checked after merging/remuxing. H.264 video with 8-bit 4:2:0
pixels and AAC audio can be kept as-is; other codecs are converted to these
formats in MP4. Original audio remains preferred even when it needs conversion
from Opus. HDR video is tone-mapped to SDR when converting. A failed conversion
leaves the downloaded input intact and reports an error.

Conversion takes additional time and can increase file size: the 500 MB limit
applies to downloaded streams, not the final converted file.

To repair an existing download while keeping the original (requires Python 3,
ffmpeg, and ffprobe on your computer):

```bash
python3 iphone_compatible.py input.mp4 output_iphone.mp4
```

Omit the output path to replace an MP4 in place after a successful conversion.
Existing files at a separate output path are never overwritten.

### YouTube bot check

For a single anonymous YouTube video URL, the script asks yt-dlp to check
the embedded player alongside its default players. Sometimes the embedded
player can play a public video even when the others ask for sign-in.
If YouTube still says "Sign in to confirm you're not a bot", the script
waits 60 seconds and retries once. Playlists, batches, `list.txt` and
signed-in downloads use the default players without a retry.

If the check persists, try again later or use a signed-in session. YouTube
can temporarily or permanently block accounts used with yt-dlp. Consider a
separate account and use it only when needed.

#### Use a browser on this computer

Sign in to YouTube in a regular browser window and retry with that browser.

```bash
./run.sh --cookies-from-browser chrome 'https://youtu.be/VIDEO_ID'
```

Replace `chrome` with your browser, such as `firefox`, or specify a profile
like `'chrome:Profile 1'`. Omit the URL to read `list.txt`. The same format,
size and iPhone playback settings apply.

This option runs yt-dlp on the host so it can access your browser and OS
keyring. It ignores yt-dlp configuration files and `cookies.txt` to avoid
exporting the browser's cookies. Only use it with URLs you trust. If YouTube
still asks you to sign in, check the selected profile or try the Docker
method below.

If `yt-dlp` is on your PATH, use a current version with Deno and the required
[YouTube dependencies](https://github.com/yt-dlp/yt-dlp/wiki/EJS). Otherwise
`run.sh` installs and updates yt-dlp, Deno and keyring support in a cached
Python virtual environment. This requires Python 3.11 or newer with `venv`.

#### Use a cookies file with Docker

To keep downloading in Docker, export a YouTube session on a computer with a
browser.

1. Open a private (incognito) browser window and sign in to YouTube.
2. In the same tab, go to `https://www.youtube.com/robots.txt`. Keep this the
   only private tab.
3. Export the `youtube.com` cookies in Netscape format with a cookies.txt
   browser extension. Save them as `cookies.txt` next to `download.sh`.
   Browsers don't run extensions in private windows by default: allow it
   first (Chrome: the extension's Details, Allow in Incognito; Firefox: the
   extension's Manage page, Run in Private Windows).
4. Close the private window. Otherwise YouTube soon replaces the cookies you
   exported.
5. Run `chmod 600 cookies.txt`, then run `./run.sh` again.

`cookies.txt` signs in as your account, so don't share it; `.gitignore`
keeps it out of Git. yt-dlp rewrites it after every run with the session's
latest cookies, so keep it writable. Export the cookies again if yt-dlp warns
that they are no longer valid, or if the bot check comes back while
`cookies.txt` exists: YouTube may have signed the session out. If yt-dlp
reports `invalid Netscape format cookies file` or `skipping cookie file
entry`, the message can contain cookie values. Keep the message private
and export `cookies.txt` again.

Both sign-in methods use yt-dlp's `-t sleep` preset to pause between
requests and wait 10–20 seconds before downloading each stream. Video and
audio downloaded separately each incur this delay.
See yt-dlp's
[cookie export guide](https://github.com/yt-dlp/yt-dlp/wiki/Extractors#exporting-youtube-cookies)
and [FAQ](https://github.com/yt-dlp/yt-dlp/wiki/FAQ#how-do-i-pass-cookies-to-yt-dlp).

### Upload to FTP

```bash
bash upload.sh [HOST] [PORT] [USER] [PASS]
```

Defaults: `192.168.1.119:2121`, user `asdf`. Uploads all `ytdlp_*` files into a timestamped directory on the FTP server.

## Scripts

| Script | Purpose |
|---|---|
| `run.sh` | Runs the download in Docker or on the host for browser sign-in |
| `download.sh` | Calls yt-dlp with the selected authentication, format and size settings |
| `iphone_compatible.py` | Checks codecs and converts incompatible streams for iPhone playback |
| `upload.sh` | Uploads downloaded files to an FTP server |
