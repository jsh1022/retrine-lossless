from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest

REPO_ROOT = Path(__file__).resolve().parent.parent
SCRIPTS = Path(__file__).resolve().parent
LOCAL_ROOT_SH = SCRIPTS / "local-root.sh"
LOCAL_PATHS_PY = SCRIPTS / "local_paths.py"

_spec = importlib.util.spec_from_file_location("local_paths", LOCAL_PATHS_PY)
local_paths = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(local_paths)


def _git_env(extra: dict[str, str] | None = None) -> dict[str, str]:
    env = {
        k: v
        for k, v in os.environ.items()
        if k not in ("GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR")
    }
    env.update(
        {
            "GIT_CONFIG_GLOBAL": os.devnull,
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_AUTHOR_NAME": "Test",
            "GIT_COMMITTER_NAME": "Test",
            "GIT_AUTHOR_EMAIL": "test@example.org",
            "GIT_COMMITTER_EMAIL": "test@example.org",
        }
    )
    if extra:
        env.update(extra)
    return env


def _git(cwd: Path, *args: str, env: dict[str, str] | None = None) -> str:
    proc = subprocess.run(
        ["git", *args],
        cwd=cwd,
        env=_git_env(env),
        check=True,
        capture_output=True,
        text=True,
    )
    return proc.stdout.strip()


def _init_repo(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True)
    _git(path, "init", "-b", "main")
    (path / "README").write_text("seed\n", encoding="utf-8")
    _git(path, "add", "README")
    _git(path, "commit", "-m", "initial")


def _run_sh_helper(shell: list[str], body: str, env: dict[str, str] | None = None) -> subprocess.CompletedProcess:
    script = f'. "{LOCAL_ROOT_SH}"\n{body}\n'
    run_env = os.environ.copy()
    if env:
        run_env.update(env)
    return subprocess.run(shell + ["-c", script], capture_output=True, text=True, env=run_env)


def _write_executable(path: Path, content: str) -> None:
    path.write_text(content, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


class LocalPathsTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        self.main = self.base / "main checkout"
        self.worktree = self.base / "linked worktree"
        _init_repo(self.main)
        _git(self.main, "worktree", "add", "-b", "wt-branch", str(self.worktree))

    def _check_shell_both(self, body: str, env: dict[str, str] | None = None) -> list[subprocess.CompletedProcess]:
        shells = [["/bin/sh", "-eu"], ["bash", "-euo", "pipefail"]]
        return [_run_sh_helper(sh, body, env=env) for sh in shells]

    def test_linked_worktree_fallback_with_spaces(self):
        (self.main / ".signing.env").write_text("SIGN_P12=cert.p12\n", encoding="utf-8")
        (self.main / "ipa").mkdir()
        ipa_920 = self.main / "ipa" / "Spotify-9.2.0.ipa"
        ipa_922 = self.main / "ipa" / "Spotify-9.2.2.ipa"
        ipa_920.write_text("ipa0", encoding="utf-8")
        ipa_922.write_text("ipa2", encoding="utf-8")

        self.assertEqual(local_paths.main_checkout_root(self.worktree), self.main)
        self.assertEqual(local_paths.resolve_local_file(self.worktree, ".signing.env"), self.main / ".signing.env")
        self.assertEqual(local_paths.resolve_default_ipa(self.worktree, "Spotify-9.2.2.ipa"), ipa_922)
        self.assertEqual(local_paths.resolve_default_ipa(self.worktree), ipa_920)
        self.assertEqual(local_paths.resolve_ipa_dir(self.worktree), self.main / "ipa")

        cli = subprocess.run(
            [sys.executable, "-B", str(LOCAL_PATHS_PY), "--root", str(self.worktree), "--default-ipa", "Spotify-9.2.2.ipa"],
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertEqual(cli.stdout.strip(), str(ipa_922))

        for proc in self._check_shell_both(f'retrine_main_root "{self.worktree}"'):
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(proc.stdout.strip(), str(self.main))
        for proc in self._check_shell_both(f'retrine_find_local "{self.worktree}" .signing.env'):
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(proc.stdout.strip(), str(self.main / ".signing.env"))
        for proc in self._check_shell_both(f'retrine_find_ipa "{self.worktree}" Spotify-9.2.2.ipa'):
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(proc.stdout.strip(), str(ipa_922))
        for proc in self._check_shell_both(f'retrine_find_ipa "{self.worktree}"'):
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(proc.stdout.strip(), str(ipa_920))

    def test_local_worktree_precedence(self):
        (self.main / ".signing.env").write_text("SIGN_P12=main.p12\n", encoding="utf-8")
        (self.worktree / ".signing.env").write_text("SIGN_P12=local.p12\n", encoding="utf-8")
        (self.main / "ipa").mkdir()
        (self.worktree / "ipa").mkdir()
        (self.main / "ipa" / "Spotify-9.2.2.ipa").write_text("main", encoding="utf-8")
        local_ipa = self.worktree / "ipa" / "Spotify-9.2.0.ipa"
        local_ipa.write_text("local", encoding="utf-8")

        self.assertEqual(local_paths.resolve_local_file(self.worktree, ".signing.env"), self.worktree / ".signing.env")
        self.assertEqual(local_paths.resolve_default_ipa(self.worktree, "Spotify-9.2.2.ipa"), local_ipa)
        self.assertEqual(local_paths.resolve_ipa_dir(self.worktree), self.worktree / "ipa")

        for proc in self._check_shell_both(f'retrine_find_local "{self.worktree}" .signing.env'):
            self.assertEqual(proc.returncode, 0)
            self.assertEqual(proc.stdout.strip(), str(self.worktree / ".signing.env"))
        for proc in self._check_shell_both(f'retrine_find_ipa "{self.worktree}" Spotify-9.2.2.ipa'):
            self.assertEqual(proc.returncode, 0)
            self.assertEqual(proc.stdout.strip(), str(local_ipa))

    def test_main_checkout_has_no_fallback(self):
        self.assertIsNone(local_paths.main_checkout_root(self.main))
        self.assertEqual(local_paths.resolve_local_file(self.main, ".signing.env"), self.main / ".signing.env")
        self.assertIsNone(local_paths.resolve_default_ipa(self.main))
        self.assertEqual(local_paths.resolve_ipa_dir(self.main), self.main / "ipa")

        for proc in self._check_shell_both(f'retrine_main_root "{self.main}"'):
            self.assertEqual(proc.returncode, 0)
            self.assertEqual(proc.stdout, "")
        for proc in self._check_shell_both(f'retrine_find_local "{self.main}" .missing'):
            self.assertEqual(proc.returncode, 1)
            self.assertEqual(proc.stdout, "")
        for proc in self._check_shell_both(f'retrine_find_ipa "{self.main}"'):
            self.assertEqual(proc.returncode, 1)
            self.assertEqual(proc.stdout, "")

    def test_non_git_subdir_bare_and_submodule_do_not_fallback(self):
        non_git = self.base / "plain dir"
        non_git.mkdir()
        subdir = self.worktree / "nested"
        subdir.mkdir()

        bare_named = self.base / "bare.git"
        _git(self.base, "init", "--bare", str(bare_named))
        _git(self.main, "push", str(bare_named), "HEAD:refs/heads/main")
        bare_wt = self.base / "bare worktree"
        _git(bare_named, "worktree", "add", "-b", "b1", str(bare_wt), "main")

        bare_dotgit_parent = self.base / "bare parent"
        bare_dotgit = bare_dotgit_parent / ".git"
        bare_dotgit_parent.mkdir()
        _git(bare_dotgit_parent, "init", "--bare", str(bare_dotgit))
        _git(self.main, "push", str(bare_dotgit), "HEAD:refs/heads/main")
        bare_dotgit_wt = self.base / "bare dotgit worktree"
        _git(bare_dotgit, "worktree", "add", "-b", "b2", str(bare_dotgit_wt), "main")

        sub_origin = self.base / "sub origin"
        _init_repo(sub_origin)
        super_repo = self.base / "super repo"
        _init_repo(super_repo)
        _git(super_repo, "-c", "protocol.file.allow=always", "submodule", "add", str(sub_origin), "vendor/sub")
        sub_path = super_repo / "vendor" / "sub"

        for candidate in (non_git, subdir, bare_named, bare_wt, bare_dotgit, bare_dotgit_wt, sub_path):
            with self.subTest(candidate=candidate.name):
                self.assertIsNone(local_paths.main_checkout_root(candidate))
                for proc in self._check_shell_both(f'retrine_main_root "{candidate}"'):
                    self.assertEqual(proc.returncode, 0, proc.stderr)
                    self.assertEqual(proc.stdout, "")

    def test_outer_git_env_vars_do_not_hijack_resolution(self):
        hijack_repo = self.base / "other repo"
        _init_repo(hijack_repo)
        hijack_wt = self.base / "other worktree"
        _git(hijack_repo, "worktree", "add", "-b", "hijack", str(hijack_wt))
        hijack_git_dir = _git(hijack_wt, "rev-parse", "--git-dir")
        hijack_env = {
            "GIT_DIR": hijack_git_dir,
            "GIT_WORK_TREE": str(hijack_wt),
            "GIT_COMMON_DIR": str(hijack_repo / ".git"),
        }

        old_env = os.environ.copy()
        try:
            os.environ.update(hijack_env)
            self.assertEqual(local_paths.main_checkout_root(self.worktree), self.main)
            self.assertIsNone(local_paths.main_checkout_root(self.main))
            non_git = self.base / "unrelated"
            non_git.mkdir()
            self.assertIsNone(local_paths.main_checkout_root(non_git))
        finally:
            os.environ.clear()
            os.environ.update(old_env)

        for proc in self._check_shell_both(f'retrine_main_root "{self.worktree}"', env=hijack_env):
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(proc.stdout.strip(), str(self.main))
        for proc in self._check_shell_both(f'retrine_main_root "{self.main}"', env=hijack_env):
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(proc.stdout, "")


class IntegrationWorktreeTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        self.main = self.base / "main checkout"
        self.worktree = self.base / "feature worktree"
        self.main.mkdir()

        # Copy the real repo files under test into a clean temporary git repo.
        (self.main / "scripts").mkdir()
        for name in ("local-root.sh", "local_paths.py", "install.sh"):
            shutil.copy2(REPO_ROOT / "scripts" / name, self.main / "scripts" / name)
        shutil.copy2(REPO_ROOT / "Makefile", self.main / "Makefile")
        (self.main / "NativeDownloads" / "tools").mkdir(parents=True)
        shutil.copy2(
            REPO_ROOT / "NativeDownloads" / "tools" / "pixie_target.py",
            self.main / "NativeDownloads" / "tools" / "pixie_target.py",
        )
        shutil.copytree(
            REPO_ROOT / "NativeDownloads" / "targets",
            self.main / "NativeDownloads" / "targets",
        )

        _git(self.main, "init", "-b", "main")
        _git(self.main, "add", ".")
        _git(self.main, "commit", "-m", "fixture")
        _git(self.main, "worktree", "add", "-b", "wt", str(self.worktree))

        self.print_mk = self.base / "print.mk"
        self.print_mk.write_text('print-ipa:\n\t@printf "%s\\n" "$$IPA"\n', encoding="utf-8")

    def _make_ipa(self, cwd: Path, *args: str, env: dict[str, str] | None = None, make_bin: str = "make") -> str:
        run_env = _git_env(env)
        run_env.pop("IPA", None)
        if env and "IPA" in env:
            run_env["IPA"] = env["IPA"]
        proc = subprocess.run(
            [make_bin, "-s", "-f", "Makefile", "-f", str(self.print_mk), *args, "print-ipa"],
            cwd=cwd,
            env=run_env,
            capture_output=True,
            text=True,
            check=True,
        )
        return proc.stdout.rstrip("\n")

    def test_pixie_target_primary_ipa_resolution(self):
        tool = self.worktree / "NativeDownloads" / "tools" / "pixie_target.py"
        expected_name = "Spotify-9.2.2.ipa"

        # Absent everywhere -> worktree-local path with expected filename.
        out = subprocess.run(
            [sys.executable, "-B", str(tool), "--primary-ipa"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        self.assertEqual(Path(out), self.worktree / "ipa" / expected_name)
        self.assertEqual(Path(out).name, expected_name)

        # Present only in main checkout -> resolves main checkout IPA.
        (self.main / "ipa").mkdir()
        main_ipa = self.main / "ipa" / expected_name
        main_ipa.write_text("main", encoding="utf-8")
        out = subprocess.run(
            [sys.executable, "-B", str(tool), "--primary-ipa"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        self.assertEqual(Path(out), main_ipa)

        # B1: Worktree has another local IPA (9.2.0) -> stays in worktree/ipa instead of main 9.2.2.
        (self.worktree / "ipa").mkdir()
        (self.worktree / "ipa" / "Spotify-9.2.0.ipa").write_text("local0", encoding="utf-8")
        out = subprocess.run(
            [sys.executable, "-B", str(tool), "--primary-ipa"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        self.assertEqual(Path(out), self.worktree / "ipa" / expected_name)

        # Present in worktree too -> worktree wins.
        local_ipa = self.worktree / "ipa" / expected_name
        local_ipa.write_text("local", encoding="utf-8")
        out = subprocess.run(
            [sys.executable, "-B", str(tool), "--primary-ipa"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        self.assertEqual(Path(out), local_ipa)

    def test_makefile_ipa_resolution_and_overrides(self):
        (self.main / "ipa").mkdir()
        main_920 = self.main / "ipa" / "Spotify-9.2.0.ipa"
        main_922 = self.main / "ipa" / "Spotify-9.2.2.ipa"
        main_920.write_text("main0", encoding="utf-8")

        # Only non-primary IPA in main -> both PIXIE=1 and PIXIE=0 fall back to it.
        self.assertEqual(self._make_ipa(self.worktree, "PIXIE=1"), str(main_920))
        self.assertEqual(self._make_ipa(self.worktree, "PIXIE=0"), str(main_920))

        # Primary IPA added in main -> both PIXIE=1 and PIXIE=0 pick main 9.2.2.
        main_922.write_text("main2", encoding="utf-8")
        self.assertEqual(self._make_ipa(self.worktree, "PIXIE=1"), str(main_922))
        self.assertEqual(self._make_ipa(self.worktree, "PIXIE=0"), str(main_922))

        # Explicit CLI and environment IPA overrides win over everything.
        self.assertEqual(
            self._make_ipa(self.worktree, "PIXIE=1", "IPA=/custom/cli path.ipa"),
            "/custom/cli path.ipa",
        )
        self.assertEqual(
            self._make_ipa(self.worktree, "PIXIE=0", env={"IPA": "/custom/env path.ipa"}),
            "/custom/env path.ipa",
        )

        # B1: Local worktree IPA (9.2.0 only) wins over main checkout 9.2.2 for BOTH PIXIE=1 and PIXIE=0.
        (self.worktree / "ipa").mkdir()
        local_920 = self.worktree / "ipa" / "Spotify-9.2.0.ipa"
        local_920.write_text("local0", encoding="utf-8")
        self.assertEqual(self._make_ipa(self.worktree, "PIXIE=1"), str(local_920))
        self.assertEqual(self._make_ipa(self.worktree, "PIXIE=0"), str(local_920))

        local_922 = self.worktree / "ipa" / "Spotify-9.2.2.ipa"
        local_922.write_text("local2", encoding="utf-8")
        self.assertEqual(self._make_ipa(self.worktree, "PIXIE=1"), str(local_922))

    def test_makefile_b2_shell_metachars_and_b3_local_space_ipa(self):
        make_bins = ["make"]
        if shutil.which("gmake"):
            make_bins.append("gmake")

        # B3: Local IPA filename with spaces is not truncated under PIXIE=0 or PIXIE=1.
        (self.main / "ipa").mkdir()
        (self.main / "ipa" / "Spotify-9.2.2.ipa").write_text("main2", encoding="utf-8")
        (self.worktree / "ipa").mkdir()
        spaced_local = self.worktree / "ipa" / "Spotify Test.ipa"
        spaced_local.write_text("spaced", encoding="utf-8")
        for make_bin in make_bins:
            with self.subTest(case="B3", make=make_bin):
                self.assertEqual(self._make_ipa(self.worktree, "PIXIE=0", make_bin=make_bin), str(spaced_local))
                self.assertEqual(self._make_ipa(self.worktree, "PIXIE=1", make_bin=make_bin), str(spaced_local))

        # B2: Checkout/IPA path with spaces, literal $HOME, backticks, and double quotes passes verbatim as argv[1].
        special_main = self.base / 'main $HOME `uname` "q" dir'
        special_wt = self.base / "special wt"
        special_main.mkdir()
        (special_main / "scripts").mkdir()
        for name in ("local-root.sh", "local_paths.py"):
            shutil.copy2(REPO_ROOT / "scripts" / name, special_main / "scripts" / name)
        _write_executable(
            special_main / "scripts" / "pipeline.sh",
            "#!/usr/bin/env python3\nimport json, sys\nprint(json.dumps(sys.argv[1:]))\n",
        )
        shutil.copy2(REPO_ROOT / "Makefile", special_main / "Makefile")
        (special_main / "NativeDownloads" / "tools").mkdir(parents=True)
        shutil.copy2(
            REPO_ROOT / "NativeDownloads" / "tools" / "pixie_target.py",
            special_main / "NativeDownloads" / "tools" / "pixie_target.py",
        )
        shutil.copytree(REPO_ROOT / "NativeDownloads" / "targets", special_main / "NativeDownloads" / "targets")
        _git(special_main, "init", "-b", "main")
        _git(special_main, "add", ".")
        _git(special_main, "commit", "-m", "fixture")
        _git(special_main, "worktree", "add", "-b", "wt", str(special_wt))

        # Empty IPA omits the positional argument cleanly.
        for make_bin in make_bins:
            with self.subTest(case="B2-empty", make=make_bin):
                proc = subprocess.run(
                    [make_bin, "-s", "build"],
                    cwd=special_wt,
                    env=_git_env(),
                    capture_output=True,
                    text=True,
                    check=True,
                )
                self.assertEqual(json.loads(proc.stdout.strip()), ["--pixie"])

        (special_main / "ipa").mkdir()
        special_ipa = special_main / "ipa" / "Spotify-9.2.2.ipa"
        special_ipa.write_text("special", encoding="utf-8")
        for make_bin in make_bins:
            for pixie in ("PIXIE=1", "PIXIE=0"):
                with self.subTest(case="B2-special", make=make_bin, pixie=pixie):
                    proc = subprocess.run(
                        [make_bin, "-s", "build", pixie],
                        cwd=special_wt,
                        env=_git_env(),
                        capture_output=True,
                        text=True,
                        check=True,
                    )
                    argv = json.loads(proc.stdout.strip())
                    self.assertEqual(argv[0], str(special_ipa))

        # B2 explicit overrides: env IPA and Make-escaped CLI IPA preserve literal $HOME and spaces.
        for make_bin in make_bins:
            with self.subTest(case="B2-env-override", make=make_bin):
                proc = subprocess.run(
                    [make_bin, "-s", "build"],
                    cwd=special_wt,
                    env=_git_env({"IPA": "ipa/$HOME Demo.ipa"}),
                    capture_output=True,
                    text=True,
                    check=True,
                )
                self.assertEqual(json.loads(proc.stdout.strip())[0], "ipa/$HOME Demo.ipa")
            with self.subTest(case="B2-cli-override", make=make_bin):
                proc = subprocess.run(
                    [make_bin, "-s", "build", "IPA=ipa/$$HOME Demo.ipa"],
                    cwd=special_wt,
                    env=_git_env(),
                    capture_output=True,
                    text=True,
                    check=True,
                )
                self.assertEqual(json.loads(proc.stdout.strip())[0], "ipa/$HOME Demo.ipa")

    def test_install_sh_fallback_precedence_isolation_and_secret_safety(self):
        stub_bin = self.base / "stub bin"
        stub_bin.mkdir()
        record_file = self.base / "record.jsonl"

        _write_executable(
            stub_bin / "security",
            """#!/usr/bin/env python3
import json, os, sys
with open(os.environ["STUB_RECORD"], "a", encoding="utf-8") as fh:
    fh.write(json.dumps({"tool": "security", "argv": sys.argv[1:], "cwd": os.getcwd()}) + "\\n")
print("<plist/>")
""",
        )
        _write_executable(
            stub_bin / "plutil",
            """#!/usr/bin/env python3
print("TEAM123.com.example.retrine")
""",
        )
        _write_executable(
            stub_bin / "zsign",
            """#!/usr/bin/env python3
import json, os, pathlib, sys
cwd = pathlib.Path(os.getcwd())
(cwd / ".zsign_cache").mkdir(exist_ok=True)
(cwd / ".zsign_cache" / "marker").write_text("ok", encoding="utf-8")
if "-o" in sys.argv:
    out_path = pathlib.Path(sys.argv[sys.argv.index("-o") + 1])
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text("signed", encoding="utf-8")
with open(os.environ["STUB_RECORD"], "a", encoding="utf-8") as fh:
    fh.write(json.dumps({"tool": "zsign", "argv": sys.argv[1:], "cwd": os.getcwd()}) + "\\n")
""",
        )
        _write_executable(
            stub_bin / "xcrun",
            """#!/usr/bin/env python3
import json, os, sys
with open(os.environ["STUB_RECORD"], "a", encoding="utf-8") as fh:
    fh.write(json.dumps({"tool": "xcrun", "argv": sys.argv[1:], "cwd": os.getcwd()}) + "\\n")
if "install" in sys.argv:
    print("installationURL: file:///var/mobile/App")
""",
        )

        # Create relative cert & profile in main checkout (with spaces in main path).
        main_certs = self.main / "certs dir"
        main_certs.mkdir()
        main_p12 = main_certs / "dev.p12"
        main_profile = main_certs / "dev.mobileprovision"
        main_p12.write_text("p12", encoding="utf-8")
        main_profile.write_text("profile", encoding="utf-8")

        secret_pw = "super-secret-signing-pass-98765"
        secret_token = "super-secret-phone-token-54321"
        (self.main / ".signing.env").write_text(
            f'SIGN_P12="certs dir/dev.p12"\n'
            f'SIGN_PROFILE="certs dir/dev.mobileprovision"\n'
            f'SIGN_P12_PASSWORD="{secret_pw}"\n',
            encoding="utf-8",
        )
        (self.main / ".phone.env").write_text(
            f'PHONE_UDID="00008110-MAINUDID" # comment to strip\n'
            f'PHONE_TOKEN="{secret_token}"\n',
            encoding="utf-8",
        )

        (self.worktree / "out").mkdir()
        input_ipa = self.worktree / "out" / "test.ipa"
        input_ipa.write_text("unsigned", encoding="utf-8")

        base_env = _git_env(
            {
                "PATH": f"{stub_bin}:{os.environ['PATH']}",
                "STUB_RECORD": str(record_file),
            }
        )
        for key in ("SIGN_P12", "SIGN_PROFILE", "SIGN_P12_PASSWORD", "PHONE_UDID"):
            base_env.pop(key, None)

        # 1. Fallback from main checkout: relative paths resolved against main, cache/output stay in worktree.
        proc = subprocess.run(
            [str(self.worktree / "scripts" / "install.sh"), "out/test.ipa"],
            cwd=self.worktree,
            env=base_env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        combined = proc.stdout + proc.stderr
        for sensitive in (secret_pw, secret_token, str(main_p12), str(main_profile)):
            self.assertNotIn(sensitive, combined)

        records = [json.loads(line) for line in record_file.read_text(encoding="utf-8").splitlines()]
        zsign_rec = next(r for r in records if r["tool"] == "zsign")
        self.assertEqual(Path(zsign_rec["cwd"]).resolve(), self.worktree)
        self.assertEqual(zsign_rec["argv"][zsign_rec["argv"].index("-k") + 1], str(main_p12))
        self.assertEqual(zsign_rec["argv"][zsign_rec["argv"].index("-m") + 1], str(main_profile))
        install_rec = next(r for r in records if r["tool"] == "xcrun" and "install" in r["argv"])
        self.assertEqual(install_rec["argv"][install_rec["argv"].index("--device") + 1], "00008110-MAINUDID")

        self.assertTrue((self.worktree / ".zsign_cache" / "marker").is_file())
        self.assertFalse((self.main / ".zsign_cache").exists())
        self.assertTrue((self.worktree / "out" / "test-signed.ipa").is_file())
        self.assertFalse((self.main / "out").exists())

        # 2. Exported PHONE_UDID takes precedence over fallback .phone.env.
        record_file.unlink()
        override_env = dict(base_env, PHONE_UDID="00008110-ENVUDID")
        proc = subprocess.run(
            [str(self.worktree / "scripts" / "install.sh"), "out/test.ipa"],
            cwd=self.worktree,
            env=override_env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        records = [json.loads(line) for line in record_file.read_text(encoding="utf-8").splitlines()]
        install_rec = next(r for r in records if r["tool"] == "xcrun" and "install" in r["argv"])
        self.assertEqual(install_rec["argv"][install_rec["argv"].index("--device") + 1], "00008110-ENVUDID")

        # 3. B4(a): Inherited SIGN_P12/SIGN_PROFILE matching fallback .signing.env resolves against main even when worktree also has that relative path.
        record_file.unlink()
        for root in (self.main, self.worktree):
            (root / "Developer").mkdir(exist_ok=True)
            (root / "Developer" / "cert.p12").write_text("p12", encoding="utf-8")
            (root / "Developer" / "dev.mobileprovision").write_text("prof", encoding="utf-8")
            (root / "Developer" / "custom.p12").write_text("custom-p12", encoding="utf-8")
            (root / "Developer" / "custom.mobileprovision").write_text("custom-prof", encoding="utf-8")
        (self.main / ".signing.env").write_text(
            'SIGN_P12="Developer/cert.p12"\n'
            'SIGN_PROFILE="Developer/dev.mobileprovision"\n'
            f'SIGN_P12_PASSWORD="{secret_pw}"\n',
            encoding="utf-8",
        )
        same_rel_env = dict(
            base_env,
            SIGN_P12="Developer/cert.p12",
            SIGN_PROFILE="Developer/dev.mobileprovision",
        )
        proc = subprocess.run(
            [str(self.worktree / "scripts" / "install.sh"), "out/test.ipa"],
            cwd=self.worktree,
            env=same_rel_env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        records = [json.loads(line) for line in record_file.read_text(encoding="utf-8").splitlines()]
        zsign_rec = next(r for r in records if r["tool"] == "zsign")
        self.assertEqual(zsign_rec["argv"][zsign_rec["argv"].index("-k") + 1], str(self.main / "Developer" / "cert.p12"))
        self.assertEqual(
            zsign_rec["argv"][zsign_rec["argv"].index("-m") + 1],
            str(self.main / "Developer" / "dev.mobileprovision"),
        )

        # 4. B4(b): Inherited SIGN_P12/SIGN_PROFILE NOT assigned by fallback .signing.env stays worktree-relative even when main also has it.
        record_file.unlink()
        (self.main / ".signing.env").write_text(
            f'SIGN_P12_PASSWORD="{secret_pw}"\n',
            encoding="utf-8",
        )
        inherited_env = dict(
            base_env,
            SIGN_P12="Developer/custom.p12",
            SIGN_PROFILE="Developer/custom.mobileprovision",
        )
        proc = subprocess.run(
            [str(self.worktree / "scripts" / "install.sh"), "out/test.ipa"],
            cwd=self.worktree,
            env=inherited_env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        records = [json.loads(line) for line in record_file.read_text(encoding="utf-8").splitlines()]
        zsign_rec = next(r for r in records if r["tool"] == "zsign")
        self.assertEqual(zsign_rec["argv"][zsign_rec["argv"].index("-k") + 1], "Developer/custom.p12")
        self.assertEqual(zsign_rec["argv"][zsign_rec["argv"].index("-m") + 1], "Developer/custom.mobileprovision")

        # 5. Local .signing.env in worktree wins over main checkout .signing.env.
        record_file.unlink()
        local_certs = self.worktree / "local certs"
        local_certs.mkdir()
        (local_certs / "wt.p12").write_text("wt-p12", encoding="utf-8")
        (local_certs / "wt.mobileprovision").write_text("wt-prof", encoding="utf-8")
        (self.worktree / ".signing.env").write_text(
            'SIGN_P12="local certs/wt.p12"\n'
            'SIGN_PROFILE="local certs/wt.mobileprovision"\n'
            'SIGN_P12_PASSWORD="local-secret-password"\n',
            encoding="utf-8",
        )
        proc = subprocess.run(
            [str(self.worktree / "scripts" / "install.sh"), "out/test.ipa"],
            cwd=self.worktree,
            env=base_env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        records = [json.loads(line) for line in record_file.read_text(encoding="utf-8").splitlines()]
        zsign_rec = next(r for r in records if r["tool"] == "zsign")
        self.assertEqual(zsign_rec["argv"][zsign_rec["argv"].index("-k") + 1], "local certs/wt.p12")
        self.assertEqual(zsign_rec["argv"][zsign_rec["argv"].index("-m") + 1], "local certs/wt.mobileprovision")
        self.assertNotIn("local-secret-password", proc.stdout + proc.stderr)

        # 6. Local .signing.env using := default preserves exported SIGN_P12 without unsetting it.
        record_file.unlink()
        (self.worktree / "Developer" / "default.p12").write_text("default-p12", encoding="utf-8")
        (self.worktree / "Developer" / "exported.p12").write_text("exported-p12", encoding="utf-8")
        (self.worktree / ".signing.env").write_text(
            ': "${SIGN_P12:=Developer/default.p12}"\n'
            'SIGN_PROFILE="local certs/wt.mobileprovision"\n'
            'SIGN_P12_PASSWORD="local-secret-password"\n',
            encoding="utf-8",
        )
        local_default_env = dict(base_env, SIGN_P12="Developer/exported.p12")
        proc = subprocess.run(
            [str(self.worktree / "scripts" / "install.sh"), "out/test.ipa"],
            cwd=self.worktree,
            env=local_default_env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        records = [json.loads(line) for line in record_file.read_text(encoding="utf-8").splitlines()]
        zsign_rec = next(r for r in records if r["tool"] == "zsign")
        self.assertEqual(zsign_rec["argv"][zsign_rec["argv"].index("-k") + 1], "Developer/exported.p12")


if __name__ == "__main__":
    unittest.main()
