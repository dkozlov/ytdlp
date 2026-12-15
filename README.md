# ytdlp

Download videos with [yt-dlp](https://github.com/yt-dlp/yt-dlp) inside Docker and optionally upload them to an FTP server.

## Prerequisites

- Docker (auto-installed by `run.sh` if missing)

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

YouTube sometimes stops a download with "Sign in to confirm you're not a bot".
It does this when it distrusts your IP address, often after many downloads,
and the block may clear on its own after a while. To get past it, give yt-dlp
the cookies of a signed-in YouTube session:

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
entry`, the message contains your cookie values, so don't paste it anywhere;
export `cookies.txt` again instead. (`--cookies-from-browser` doesn't work
here, because downloads run inside Docker without your browser.)

While `cookies.txt` exists, downloads are slower: yt-dlp's `-t sleep` preset
pauses between requests and waits 10–20 seconds before each stream it
downloads. That is twice per video when video and audio are downloaded
separately. YouTube can block an account used with yt-dlp, temporarily or
permanently, and this pacing lowers that risk. Consider a separate account.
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
| `run.sh` | Runs the download inside a Docker container with ffmpeg, yt-dlp, and Deno (the JavaScript runtime yt-dlp needs for YouTube) |
| `download.sh` | Invoked inside the container; calls yt-dlp with format/size constraints, using `cookies.txt` if present |
| `iphone_compatible.py` | Checks codecs and converts incompatible streams for iPhone playback |
| `upload.sh` | Uploads downloaded files to an FTP server |
