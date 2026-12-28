#!/usr/bin/env python3
"""Tests for nvim-review with real Neovim and tmux processes on private sockets.

Run: python3 links/bin/nvim-review.d/test_nvim_review.py
"""

import json
import os
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
NVIM_REVIEW = HERE / "nvim-review"
NVIM_CONFIG = Path(os.environ.get("NVIM_CONFIG_DIR", HERE.parents[1] / "nvim"))

INIT = f"""
vim.opt.runtimepath:prepend("{NVIM_CONFIG}")
vim.g.mapleader = " "
vim.o.swapfile = false
vim.cmd.packadd("codediff")
require("plugins.config.codediff")
require("review").setup()
"""


class NvimReviewTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="nvr-", ignore_cleanup_errors=True)
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.repo = self.tmp / "repo"
        self.repo.mkdir()
        (self.tmp / "init.lua").write_text(INIT)
        # Like some shell plugins, this profile takes arguments as its own.
        self.profile = self.tmp / ".bash_profile"
        self.profile.write_text("[ $# -eq 0 ] || exit 1\n")
        (self.tmp / ".hushlogin").touch()  # Keeps Ubuntu's sudo hint out of the output.
        self.env = {k: v for k, v in os.environ.items() if k not in ("TMUX", "TMUX_PANE", "NVIM")}
        self.env |= {"XDG_RUNTIME_DIR": str(self.tmp), "TERM": "xterm-256color", "SHELL": "/bin/bash"}
        self.env["XDG_DATA_HOME"] = os.environ.get("XDG_DATA_HOME", str(Path.home() / ".local/share"))
        self.env["HOME"] = str(self.tmp)
        self.git("init", "-q", "-b", "main")
        self.base = self.commit("one\ntwo\n")
        self.head = self.commit("one\nTWO\n")
        self.newer = self.commit("ONE\nTWO\n")

        self.socket = str(self.tmp / "tmux")
        self.addCleanup(subprocess.run, ["pkill", "-KILL", "-f", str(self.tmp)])
        self.addCleanup(self.tmux, "kill-server", check=False)
        self.tmux("-f", "/dev/null", "new-session", "-d", "-s", "work", "-x", "160", "-y", "40", "sleep 600")
        self.outside_env = dict(self.env)
        pane = self.tmux("display-message", "-p", "-t", "work", "#{pane_id}")
        self.env |= {"TMUX": f"{self.socket},1,0", "TMUX_PANE": pane}

    def git(self, *args):
        cmd = ["git", "-C", str(self.repo), "-c", "user.name=t", "-c", "user.email=t@t", *args]
        return subprocess.run(cmd, check=True, capture_output=True, text=True).stdout.strip()

    def commit(self, text):
        (self.repo / "file.txt").write_text(text)
        self.git("add", "-A")
        self.git("commit", "-qm", "c")
        return self.git("rev-parse", "HEAD")

    def tmux(self, *args, check=True):
        cmd = ["tmux", "-S", self.socket, *args]
        return subprocess.run(cmd, check=check, capture_output=True, text=True, env=self.env).stdout.strip()

    def attach_client(self):
        cmd = ["script", "-qfc", f"tmux -S {self.socket} attach -t work", "/dev/null"]
        client = subprocess.Popen(
            cmd, env=self.outside_env, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
        self.addCleanup(client.wait)
        self.addCleanup(client.stdin.close)
        self.addCleanup(client.kill)
        self.wait_for("a tmux client", lambda: self.tmux("list-clients"))

    def run_it(self, *args, code=0, env=None):
        proc = subprocess.run(
            [NVIM_REVIEW, *args],
            env=env or self.env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=20,
        )
        self.assertEqual(proc.returncode, code, proc.stderr)
        self.stderr = proc.stderr
        return json.loads(proc.stdout) if proc.stdout else None

    def open(self, *args, review_id="r", head=None, **kwargs):
        spec = ("--repo", str(self.repo), "--base", self.base, "--head", head or self.head, "--id", review_id)
        return self.run_it("open", *spec, "--session", "review/" + review_id, *args,
                           "--", "-u", str(self.tmp / "init.lua"), **kwargs)

    def wait_for(self, what, condition):
        deadline = time.monotonic() + 10
        while not (result := condition()):
            if time.monotonic() > deadline:
                self.fail(f"timed out waiting for {what}")
            time.sleep(0.05)
        return result

    def lua(self, socket, code):
        cmd = ["nvim", "--server", str(socket), "--remote-expr", f"luaeval('{code}')"]
        return subprocess.run(cmd, capture_output=True, text=True, timeout=5, env=self.env).stdout.strip()

    def start(self, review_id="r"):
        """Open a review and wait until its diff is shown; return the result and Neovim's socket."""
        known = set(self.sockets())
        result = self.open(review_id=review_id)
        socket = self.wait_for("the socket", lambda: set(self.sockets()) - known).pop()
        self.wait_for("the diff", lambda: self.shows_diff(socket))
        time.sleep(0.3)  # The review comes to the front once more when it has finished opening.
        return result, socket

    def sockets(self):
        return list((self.tmp / "nvim-review").glob("*.sock"))

    def shows_diff(self, socket):
        view = 'require("codediff.ui.lifecycle").get_panel_view(vim.api.nvim_get_current_tabpage())'
        return self.lua(socket, f"({view} or {{}}).target_revision") == self.head

    def leave_diff(self, socket):
        self.lua(socket, f'vim.cmd("tabnew {self.repo}/file.txt")')
        self.assertFalse(self.shows_diff(socket))

    def front(self):
        return self.tmux("list-clients", "-F", "#{session_name} #{pane_id}")

    def test_opens_then_resumes_in_front_of_the_user(self):
        self.attach_client()
        result, socket = self.start()
        self.assertEqual((result["action"], result["session"], result["focused"]), ("started", "review/r", True))
        self.assertEqual(self.tmux("display-message", "-p", "-t", result["pane"], "#{window_name}"), "review")
        self.assertEqual(self.front(), f"review/r {result['pane']}")
        self.assertEqual((self.tmp / "nvim-review").stat().st_mode & 0o777, 0o700)
        self.assertEqual(socket.stat().st_mode & 0o777, 0o600)

        self.leave_diff(socket)
        self.tmux("switch-client", "-t", "work")
        for command in (lambda: self.run_it("resume", "--id", "r"), self.open):
            again = command()
            self.assertEqual((again["action"], again["pane"], again["focused"]), ("resumed", result["pane"], True))
            self.assertTrue(self.shows_diff(socket))
            self.assertEqual(self.front(), f"review/r {result['pane']}")

    def test_starts_with_the_shell_config_of_the_current_user(self):
        self.env["SHELL"] = os.environ.get("SHELL", "/bin/sh")
        self.tmux("set-environment", "-g", "HOME", os.environ["HOME"])
        result, _ = self.start()
        self.assertEqual(self.tmux("display-message", "-p", "-t", result["pane"], "#{pane_dead}"), "0")

    def test_reports_why_neovim_exited_while_starting(self):
        self.attach_client()
        for profile, message in (("echo; echo no luck; exit 3", "(status 3): no luck"), ("exit 1", "printed nothing")):
            with self.subTest(profile):
                self.profile.write_text(profile + "\n")
                self.assertIsNone(self.open(code=4))
                self.assertIn(message, self.stderr)
                self.assertEqual(self.tmux("list-sessions", "-F", "#{session_name}"), "work")
                self.assertTrue(self.front().startswith("work "))

    def test_replaces_a_dead_pane_and_leaves_other_windows_alone(self):
        self.tmux("new-session", "-d", "-s", "review/r", "-n", "other", "exit 1", ";", "set", "-g", "remain-on-exit", "on")
        self.tmux("new-window", "-d", "-t", "=review/r:", "-n", "review", "exit 1")
        self.tmux("new-window", "-d", "-t", "=review/r:", "-n", "review", "sleep 600")
        result, _ = self.start()
        windows = self.tmux("list-panes", "-s", "-t", "=review/r", "-F", "#{window_name} #{pane_dead}").splitlines()
        self.assertEqual(windows[-1], "review 0")
        self.assertEqual(sorted(windows), ["other 1", "review 0", "review 0"])

    def test_open_updates_the_review_to_new_commits(self):
        result, _ = self.start()
        again = self.open(head=self.newer)
        self.assertEqual((again["action"], again["pane"]), ("updated", result["pane"]))

    def test_succeeds_without_a_tmux_client(self):
        result, socket = self.start()
        self.assertFalse(result["focused"])
        self.assertIn("no current client", self.stderr)
        self.leave_diff(socket)
        self.assertFalse(self.run_it("resume", "--id", "r", env=self.outside_env)["focused"])
        self.assertIn("in tmux session review/r", self.stderr)
        self.assertTrue(self.shows_diff(socket))

    def test_keeps_reviews_apart(self):
        first, first_socket = self.start("a")
        second, second_socket = self.start("b")
        self.leave_diff(first_socket)
        self.leave_diff(second_socket)
        self.assertEqual(self.run_it("resume", "--id", "a")["pane"], first["pane"])
        self.assertTrue(self.shows_diff(first_socket))
        self.assertFalse(self.shows_diff(second_socket))

    def test_resumes_from_other_modes(self):
        result, socket = self.start()
        for keys in ("i", "V", "d", ":terminal\n"):
            with self.subTest(keys):
                self.leave_diff(socket)
                self.tmux("send-keys", "-t", result["pane"], "-l", keys)
                time.sleep(0.3)
                self.assertEqual(self.run_it("resume", "--id", "r")["action"], "resumed")
                self.wait_for("the diff", lambda: self.shows_diff(socket))
                self.assertEqual(self.lua(socket, "vim.fn.mode()"), "n")

    def test_waits_for_an_open_prompt(self):
        result, socket = self.start()
        for keys in (":echo 1", "q:", ':call confirm("Sure?", "&Yes")\n'):
            with self.subTest(keys):
                self.leave_diff(socket)
                self.tmux("send-keys", "-t", result["pane"], "-l", keys)
                time.sleep(0.3)
                again = self.run_it("resume", "--id", "r")
                self.assertEqual((again["action"], again["pane"]), ("waiting", result["pane"]))
                self.assertFalse(self.shows_diff(socket))
                self.tmux("send-keys", "-t", result["pane"], "C-c")
                if keys == "q:":
                    self.tmux("send-keys", "-t", result["pane"], "C-c")
                self.wait_for("the diff", lambda: self.shows_diff(socket))

    def test_reports_a_neovim_that_waits_for_a_key(self):
        result, socket = self.start()
        self.leave_diff(socket)
        self.tmux("send-keys", "-t", result["pane"], "-l", "r")
        time.sleep(0.3)
        self.run_it("resume", "--id", "r", code=3)
        self.assertIn("waiting for a key", self.stderr)
        self.tmux("send-keys", "-t", result["pane"], "Escape")
        self.wait_for("the diff", lambda: self.shows_diff(socket))

    def test_reports_a_hung_neovim_and_replaces_a_dead_one(self):
        result, socket = self.start()
        pid = int(self.lua(socket, "vim.fn.getpid()"))
        os.kill(pid, signal.SIGSTOP)
        for command in (lambda: self.run_it("resume", "--id", "r", code=3), lambda: self.open(code=3)):
            command()
            self.assertIn("does not respond", self.stderr)
        os.kill(pid, signal.SIGKILL)
        self.wait_for("the pane to close", lambda: result["pane"] not in self.tmux("list-panes", "-aF", "#{pane_id}"))
        self.assertTrue(socket.exists())
        self.run_it("resume", "--id", "r", code=5)
        self.assertFalse(socket.exists())
        self.assertEqual(self.start()[0]["action"], "started")

    def test_rejects_bad_input(self):
        spec = ["--repo", str(self.repo), "--base", self.base, "--head"]
        for args in ([], ["resume"], ["open", "--nope", "x"], ["open", "--repo"], ["open", *spec, "nope"]):
            with self.subTest(args):
                self.assertIsNone(self.run_it(*args, code=2))
        self.run_it("open", *spec, self.head, code=4)
        self.assertIn("needs a terminal or --session", self.stderr)


if __name__ == "__main__":
    unittest.main()
