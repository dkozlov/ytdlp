"""Offline checks for the download scripts' authentication and error handling."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


URL = "https://youtu.be/aaa"
BOT_ERROR = "ERROR: [youtube] abc: Sign in to confirm you’re not a bot."


class DownloadTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.directory = Path(temp.name)
        for name in ("run.sh", "download.sh", "iphone_compatible.py"):
            shutil.copy(Path(__file__).with_name(name), self.directory)
        for name in ("ffmpeg", "ffprobe", "deno"):
            self.stub(name, "exit 0")
        self.stub("docker", "touch docker-called")
        self.stub("sleep", 'echo "$1" >> delays')
        self.stub("yt-dlp", """
            printf '%s\\n' "$@" > arguments
            if [ -f delays ] && [ -f succeed-on-retry ]; then
                echo downloaded
                exit 0
            fi
            if [ -n "$TEST_ERROR" ]; then
                echo "$TEST_ERROR" >&2
                exit 7
            fi
        """)

    def stub(self, name, body):
        path = self.directory / name
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(0o755)

    def run_script(self, *args, script="run.sh", error=""):
        env = dict(PATH=f"{self.directory}:{os.environ['PATH']}",
                   HOME=str(self.directory), TEST_ERROR=error)
        result = subprocess.run(
            [f"./{script}", *args], cwd=self.directory, env=env,
            capture_output=True, text=True,
        )
        self.assertFalse((self.directory / "docker-called").exists())
        return result

    def arguments(self, *args, **kwargs):
        result = self.run_script(*args, **kwargs)
        self.assertEqual(result.returncode, 0, result.stderr)
        return (self.directory / "arguments").read_text().splitlines()

    def test_default_uses_docker(self):
        self.stub("docker", """
            if [ "$1" = run ]; then
                printf '%s\\n' "$@" > arguments
            fi
        """)
        other = "https://youtube.com/watch?v=bbb&t=3s"
        args = self.arguments(f"{URL} {other}")
        self.assertIn("python:3", args)
        self.assertEqual(args[-2:], [URL, other])

    def test_browser_keeps_profile_and_overrides_cookie_file(self):
        (self.directory / "cookies.txt").touch()
        other = "https://youtube.com/watch?v=bbb&t=3s"
        args = self.arguments("--cookies-from-browser", "chrome:Profile 1", f"{URL} {other}")
        self.assertIn("--ignore-config", args)
        self.assertNotIn("--cookies", args)
        self.assertEqual(args[args.index("--cookies-from-browser") + 1], "chrome:Profile 1")
        self.assertEqual(args[args.index("-t") + 1], "sleep")
        self.assertEqual(args[-2:], [URL, other])
        self.assertIn("original", args[args.index("-f") + 1])
        self.assertIn("YTDLP_IPHONE_HELPER", args[args.index("--exec") + 1])

    def test_browser_with_list(self):
        args = self.arguments("--cookies-from-browser", "firefox")
        self.assertEqual(args[args.index("--cookies-from-browser") + 1], "firefox")
        self.assertEqual(args[args.index("-a") + 1], "list.txt")

    def test_missing_browser(self):
        result = self.run_script("--cookies-from-browser")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("browser", result.stderr.lower())
        self.assertFalse((self.directory / "arguments").exists())

    def test_cookie_file(self):
        cookies = self.directory / "cookies.txt"
        cookies.touch()
        args = self.arguments(URL, script="download.sh")
        self.assertEqual(args[args.index("--cookies") + 1], str(cookies))
        self.assertNotIn("--cookies-from-browser", args)
        self.assertNotIn("--extractor-args", args)
        self.assertEqual(args[args.index("-t") + 1], "sleep")

    def test_anonymous_share_link_includes_embedded_player(self):
        url = URL + "?is=share_token"
        args = self.arguments(url, script="download.sh")
        self.assertNotIn("--cookies", args)
        self.assertNotIn("--cookies-from-browser", args)
        self.assertEqual(args[args.index("--extractor-args") + 1],
                         "youtube:player_client=default,web_embedded")
        self.assertEqual(args[-2:], ["--", url])

    def test_extra_player_only_for_single_anonymous_youtube_video(self):
        for urls in [(), (URL, URL), (URL + "?list=foo",), ("https://example.org/video",)]:
            with self.subTest(urls=urls):
                self.assertNotIn("--extractor-args", self.arguments(*urls, script="download.sh"))
        args = self.arguments("--cookies-from-browser", "chrome", URL)
        self.assertNotIn("--extractor-args", args)

    def test_temporary_bot_check(self):
        (self.directory / "succeed-on-retry").touch()
        result = self.run_script(URL, script="download.sh", error=BOT_ERROR)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.directory / "delays").read_text(), "60\n")
        self.assertEqual(result.stdout, "downloaded\n")
        self.assertNotIn("--cookies-from-browser", result.stderr)

    def test_persistent_bot_check(self):
        result = self.run_script(URL, script="download.sh", error=BOT_ERROR)
        self.assertEqual(result.returncode, 7)
        self.assertEqual(result.stderr.count(BOT_ERROR), 2)
        self.assertIn("--cookies-from-browser", result.stderr)

    def test_no_retry_for_batches_or_signed_in_requests(self):
        for urls in [(), (URL, URL), (URL + "?list=foo",)]:
            with self.subTest(urls=urls):
                result = self.run_script(*urls, script="download.sh", error=BOT_ERROR)
                self.assertEqual(result.returncode, 7)
                self.assertEqual(result.stderr.count(BOT_ERROR), 1)
        result = self.run_script("--cookies-from-browser", "chrome", URL, error=BOT_ERROR)
        self.assertEqual(result.returncode, 7)
        self.assertIn("profile", result.stderr)
        (self.directory / "cookies.txt").touch()
        result = self.run_script(URL, script="download.sh", error=BOT_ERROR)
        self.assertEqual(result.returncode, 7)
        self.assertIn("cookies.txt", result.stderr)
        self.assertFalse((self.directory / "delays").exists())

    def test_unrelated_failure_preserves_exit_status_without_hint(self):
        error = "ERROR: [youtube] abc: Video unavailable"
        result = self.run_script(URL, script="download.sh", error=error)
        self.assertEqual(result.returncode, 7)
        self.assertEqual(result.stderr, error + "\n")


if __name__ == "__main__":
    unittest.main()
