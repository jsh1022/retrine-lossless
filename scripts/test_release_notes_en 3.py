import importlib.util
import io
import json
import os
import subprocess
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError


SCRIPTS = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("notes", SCRIPTS / "release-notes-en.py")
notes = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notes)
BRANCH = "release-please--branches--main--components--retrine"
VERSION = "1.0.1-beta.14"
TAG = "v" + VERSION
TITLE = f"## [{VERSION}](https://example.org/compare/{TAG}) (2026-12-08)"
LINKS = " ([#106](https://example.org/issues/106)) ([#110](https://example.org/issues/110)) ([abcdef1](https://example.org/commit/abcdef123))"
KO = f"\n\n### Fixes\n\n* **player:** 재생 수정{LINKS}\n\n### Performance\n\n* 로딩 개선"
EN = f"<!-- en -->\n**English**\n\n### Fixes\n\n* **player:** Fixed playback{LINKS}\n\n### Performance\n\n* Improved loading"
OLDER = "\n\n## [1.0.0](https://example.org)\n\n### Fixes\n\n* 이전 변경\n"
DOC = "# Changelog\n\n" + TITLE + KO
FULL = DOC + "\n\n" + EN + OLDER
PR_NUMBER = 148
PR_HEADER = ":robot: I have created a release *beep* *boop*"
PR_FOOTER = ("This PR was generated with [Release Please](https://github.com/googleapis/release-please). "
             "See [documentation](https://github.com/googleapis/release-please#release-please).")


def pr_body_with(notes_block, header=PR_HEADER, footer=PR_FOOTER, lead="\n\n", trail="\n"):
    return "\n".join([header, "---", lead + notes_block + trail, "---", footer])


def git(*args):
    return subprocess.run(["git", *args], check=True, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, encoding="utf-8").stdout.strip()


class ReleaseNotes(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.remote = tmp.name + "/remote.git"
        old = os.getcwd()
        os.chdir(tmp.name)
        self.addCleanup(os.chdir, old)
        env = patch.dict(os.environ, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1",
                         GIT_AUTHOR_NAME="Test", GIT_COMMITTER_NAME="Test", GIT_AUTHOR_EMAIL="test@example.org",
                         GIT_COMMITTER_EMAIL="test@example.org", RUNNER_TEMP=tmp.name, TAG_NAME=TAG,
                         GITHUB_TOKEN="test", GITHUB_REPOSITORY="oneulddu/Retrine",
                         GEMINI_API_KEY="dummy-model-key", GEMINI_MODEL="fixture-model")
        env.start()
        self.addCleanup(env.stop)
        git("init", "--bare", self.remote)
        git("init", "-b", "main", "work")
        os.chdir("work")
        git("remote", "add", "origin", self.remote)
        self.file = Path("CHANGELOG.md")
        self.seed(DOC + OLDER)
        self.tip = git("rev-parse", "HEAD")
        git("push", "origin", "HEAD:refs/heads/" + BRANCH)
        self.model_inputs = []
        self.patches = []
        self.pr_patches = []
        self.pr_body = pr_body_with(TITLE + KO)
        self.release_body = TITLE + KO
        self.reply = None
        network = patch.object(notes, "urlopen", side_effect=self.http)
        network.start()
        self.addCleanup(network.stop)

    def seed(self, text):
        self.file.write_text(text, encoding="utf-8")
        git("add", "CHANGELOG.md")
        git("commit", "-m", "fixture")
        git("push", "origin", "main")

    def http(self, req, timeout):
        if req.full_url.startswith("https://generativelanguage.googleapis.com/"):
            self.assertEqual(req.full_url, "https://generativelanguage.googleapis.com/v1beta/models/fixture-model:generateContent")
            self.assertEqual(req.get_header("X-goog-api-key"), "dummy-model-key")
            self.assertIsNone(req.get_header("Authorization"))
            payload = json.loads(req.data)
            self.assertEqual(payload["generationConfig"], {"temperature": 0, "responseMimeType": "application/json"})
            self.assertTrue(payload["systemInstruction"]["parts"][0]["text"])
            values = json.loads(payload["contents"][0]["parts"][0]["text"])
            self.model_inputs.append(list(values.values()))
            translations = {"재생 수정": "Fixed playback", "로딩 개선": "Improved loading", "추가": "Added"}
            reply = self.reply if self.reply is not None else json.dumps({k: translations[v] for k, v in values.items()})
            data = {"candidates": [{"content": {"parts": [{"thought": True, "text": "private"}, {"text": reply}]}}]}
        elif "/pulls?" in req.full_url:
            data = [{"number": PR_NUMBER, "body": self.pr_body,
                     "head": {"ref": BRANCH, "repo": {"full_name": "oneulddu/Retrine"}},
                     "labels": [{"name": "autorelease: pending"}]}]
        elif req.full_url.endswith(f"/pulls/{PR_NUMBER}") and req.method == "PATCH":
            data = json.loads(req.data)
            self.pr_patches.append(data["body"])
            self.pr_body = data["body"]
        elif req.full_url.endswith("/releases/tags/" + TAG):
            if self.release_body is None:
                raise HTTPError(req.full_url, 404, "Not found", {}, None)
            data = {"id": 27, "body": self.release_body}
        elif req.full_url.endswith("/releases/27") and req.method == "PATCH":
            data = json.loads(req.data)
            self.patches.append(data["body"])
            self.release_body = data["body"]
        else:
            raise AssertionError(req.full_url)
        return io.BytesIO(json.dumps(data).encode())

    def remote_git(self, *args):
        return git("--git-dir", self.remote, *args)

    def test_bilingual_pr_and_compiled_whats_new_preserve_each_link(self):
        notes.main("snapshot")
        notes.main("pr")
        text = self.remote_git("show", BRANCH + ":CHANGELOG.md") + "\n"
        self.assertEqual(text, FULL)
        self.assertEqual(self.model_inputs, [["재생 수정", "로딩 개선"]])
        self.assertEqual(self.pr_patches, [pr_body_with(TITLE + KO + "\n\n" + EN)])
        self.file.write_text(text, encoding="utf-8")
        header = subprocess.check_output([SCRIPTS / "whats-new.sh", VERSION, self.file], text=True)
        compiled = "".join(json.loads(line.strip()) for line in header.splitlines() if line.startswith('    "'))
        self.assertEqual(compiled.strip(), (KO + "\n\n" + EN).strip())

    def test_complete_pr_neither_translates_nor_publishes(self):
        self.seed(FULL)
        git("push", "origin", "HEAD:refs/heads/" + BRANCH)
        mtime = self.file.stat().st_mtime_ns
        with patch.object(notes, "urlopen", side_effect=AssertionError("unexpected HTTP")):
            notes.update(BRANCH, {})
        self.assertEqual(self.remote_git("rev-parse", BRANCH), git("rev-parse", "HEAD"))
        self.assertEqual(self.file.stat().st_mtime_ns, mtime)

    def test_complete_changelog_still_syncs_out_of_sync_pr_body_without_commit_or_gemini(self):
        self.seed(FULL)
        git("push", "origin", "HEAD:refs/heads/" + BRANCH)
        tip = git("rev-parse", "HEAD")
        del os.environ["GEMINI_API_KEY"]
        notes.main("snapshot")
        notes.main("pr")
        self.assertEqual(self.model_inputs, [])
        self.assertEqual(self.remote_git("rev-parse", BRANCH), tip)
        self.assertEqual(self.pr_patches, [pr_body_with(TITLE + KO + "\n\n" + EN)])

    def test_pr_body_patch_skipped_when_already_in_sync(self):
        self.seed(FULL)
        git("push", "origin", "HEAD:refs/heads/" + BRANCH)
        tip = git("rev-parse", "HEAD")
        synced = pr_body_with(TITLE + KO + "\n\n" + EN)
        extra_blank = pr_body_with(TITLE + KO + "\n\n" + EN, trail="\n\n")
        extra_comment_blanks = pr_body_with(TITLE + KO + "\n\n" + EN, trail="\n\n<!-- rp-trail-meta -->\n\n")
        del os.environ["GEMINI_API_KEY"]
        for name, body in (
            ("lf", synced),
            ("crlf", synced.replace("\n", "\r\n")),
            ("extra_trailing_blank_lines", extra_blank),
            ("trailing_comment_with_extra_blanks", extra_comment_blanks),
        ):
            with self.subTest(case=name):
                self.pr_body = body
                self.pr_patches.clear()
                notes.main("snapshot")
                notes.main("pr")
                self.assertEqual(self.model_inputs, [])
                self.assertEqual(self.remote_git("rev-parse", BRANCH), tip)
                self.assertEqual(self.pr_patches, [])

    def test_pr_body_preserves_framing_extra_and_metadata_comments(self):
        self.seed(FULL)
        git("push", "origin", "HEAD:refs/heads/" + BRANCH)
        header = "<!-- rp-header-meta -->\n" + PR_HEADER
        footer = "\nExtra note\n\n" + PR_FOOTER + "\n<!-- rp-footer-meta -->"
        trail = "\n\n<!--\nrp-trail-meta\n-->\n\n"
        self.pr_body = pr_body_with(TITLE + KO, header=header, footer=footer, trail=trail)
        expected = pr_body_with(TITLE + KO + "\n\n" + EN, header=header, footer=footer, trail=trail)
        notes.main("snapshot")
        notes.main("pr")
        self.assertEqual(self.pr_patches, [expected])
        # Verify Release Please v5 extractSingleRelease compatibility: heading is first after trimming middle.
        lines = expected.split("\n")
        middle = "\n".join(lines[lines.index("---") + 1:len(lines) - 1 - lines[::-1].index("---")]).strip()
        self.assertTrue(middle.startswith(TITLE))
        # Second pass is a strict no-op even with metadata comments and extra trailing blank lines.
        self.pr_patches.clear()
        notes.main("pr")
        self.assertEqual(self.pr_patches, [])

    def test_unexpected_pr_body_formats_fail_without_translating_committing_or_patching(self):
        other_title = f"## [9.9.9](https://example.org/compare/v9.9.9) (2026-12-08)"
        cases = {
            "none": None,
            "empty": "",
            "no_dividers": TITLE + KO,
            "single_divider": PR_HEADER + "\n---\n\n\n" + TITLE + KO,
            "three_dividers": pr_body_with(TITLE + KO, footer="---\n" + PR_FOOTER),
            "overflow": "This release is too large to preview in the pull request body. View the full release notes here: https://example.org/blob/b/release-notes.md",
            "multi_component_details": pr_body_with(f"<details><summary>retrine: {VERSION}</summary>\n\n{TITLE + KO}\n</details>"),
            "version_mismatch": pr_body_with(other_title + KO),
            "duplicate_headings": pr_body_with(TITLE + KO + "\n\n" + other_title + KO),
            "embedded_foreign_comment": pr_body_with(TITLE + KO + "\n<!-- rp-inner -->\n* 추가"),
            "non_changelog_prose": pr_body_with(TITLE + "\n\nCustom manual release description"),
            "leading_metadata_comment": pr_body_with(TITLE + KO, lead="\n<!-- rp-lead-meta -->\n\n"),
            "leading_en_marker": pr_body_with(TITLE + KO, lead="\n<!-- en -->\n\n"),
            "malformed_english_without_title": pr_body_with(TITLE + KO + "\n\n<!-- en -->\nManual English prose"),
            "malformed_english_with_manual_prose": pr_body_with(TITLE + KO + "\n\n<!-- en -->\n**English**\n\nManual English prose"),
        }
        notes.main("snapshot")
        for name, bad_body in cases.items():
            with self.subTest(case=name):
                self.pr_body = bad_body
                self.model_inputs.clear()
                self.pr_patches.clear()
                with self.assertRaises(ValueError):
                    notes.main("pr")
                self.assertEqual(self.model_inputs, [])
                self.assertEqual(self.remote_git("rev-parse", BRANCH), self.tip)
                self.assertEqual(self.pr_patches, [])

    def test_force_push_only_translates_new_descriptions(self):
        notes.main("snapshot")
        notes.main("pr")
        notes.main("snapshot")
        self.seed(DOC + "\n* 추가" + OLDER)
        git("push", "--force", "origin", "HEAD:refs/heads/" + BRANCH)
        self.pr_body = pr_body_with(TITLE + KO + "\n* 추가")
        self.model_inputs.clear()
        self.pr_patches.clear()
        notes.main("pr")
        self.assertEqual(self.model_inputs, [["추가"]])
        self.assertIn(EN + "\n* Added" + OLDER.rstrip(), self.remote_git("show", BRANCH + ":CHANGELOG.md"))
        self.assertEqual(self.pr_patches, [pr_body_with(TITLE + KO + "\n* 추가\n\n" + EN + "\n* Added")])

    def test_bad_model_output_leaves_pr_unchanged(self):
        for reply in ('{"0":"Fixed"}', '{"0":"Fixed","1":""}', 'not JSON', '{"0":"a","0":"b","1":"c"}'):
            with self.subTest(reply=reply):
                self.reply = reply
                with self.assertRaises(ValueError):
                    notes.update(BRANCH, {})
                self.assertEqual(self.remote_git("rev-parse", BRANCH), self.tip)
                self.assertEqual(self.file.read_text(encoding="utf-8"), DOC + OLDER)

    def tag(self):
        git("tag", TAG)
        git("push", "origin", "refs/tags/" + TAG)

    def test_tag_with_english_syncs_without_translation_or_commit(self):
        self.seed(FULL)
        self.tag()
        notes.release(TAG, {})
        self.assertEqual(self.model_inputs, [])
        self.assertEqual(self.remote_git("rev-parse", "main"), git("rev-parse", TAG))
        self.assertEqual(self.patches, [TITLE + KO + "\n\n" + EN])

    def test_tag_without_english_repairs_main_and_release(self):
        self.tag()
        notes.release(TAG, {})
        self.assertEqual(self.patches, [TITLE + KO + "\n\n" + EN])
        self.assertEqual(self.remote_git("show", "main:CHANGELOG.md") + "\n", FULL)
        self.assertEqual(self.remote_git("log", "-1", "--format=%s", "main"), f"docs: {VERSION} 영문 릴리스 노트 추가")

    def test_key_needed_only_for_uncached_descriptions(self):
        del os.environ["GEMINI_API_KEY"]
        with self.assertRaisesRegex(ValueError, "GEMINI_API_KEY"):
            notes.update(BRANCH, {})
        self.assertEqual(self.remote_git("rev-parse", BRANCH), self.tip)
        _, _, cache, _ = notes.existing(KO + "\n\n" + EN)
        self.assertEqual(notes.bilingual(KO, cache), KO + "\n\n" + EN)

    def test_inline_marker_in_either_language_prevents_publication(self):
        for prose in ("재생 수정", "Fixed playback"):
            with self.subTest(prose=prose):
                self.seed(FULL.replace(prose, prose + " <!-- en -->"))
                git("push", "origin", "HEAD:refs/heads/" + BRANCH)
                with self.assertRaisesRegex(ValueError, "Inline English divider"):
                    notes.update(BRANCH, {})
                self.assertEqual(self.remote_git("rev-parse", BRANCH), git("rev-parse", "HEAD"))

    def test_korean_link_label_is_preserved_in_translation_and_cache(self):
        body = "\n### Fixes\n\n* [설정](guide.md) 수정"
        self.reply = json.dumps({"0": "[설정](guide.md) 수정"})
        with self.assertRaises(ValueError):
            notes.bilingual(body, {})
        self.reply = json.dumps({"0": "Fixed [설정](guide.md)"})
        expected = body + "\n\n<!-- en -->\n**English**\n\n### Fixes\n\n* Fixed [설정](guide.md)"
        self.assertEqual(notes.bilingual(body, {}), expected)
        _, _, cache, complete = notes.existing(expected)
        self.assertTrue(complete)
        del os.environ["GEMINI_API_KEY"]
        self.assertEqual(notes.bilingual(body, cache), expected)

    def test_preserved_link_cannot_replace_translated_prose(self):
        link = "[설정](guide.md)"
        body = "\n### Fixes\n\n* " + link + " 수정"
        incomplete = body + "\n\n<!-- en -->\n**English**\n\n### Fixes\n\n* " + link
        self.reply = json.dumps({"0": link})
        with self.assertRaisesRegex(ValueError, "Invalid or incomplete translation"):
            notes.bilingual(body, {})
        self.reply = json.dumps({"0": link + " fixed"})
        self.assertEqual(notes.bilingual(incomplete, {}), incomplete + " fixed")

    def test_parenthesized_issue_mid_sentence_is_not_the_commit_trailer(self):
        issue = "([#17](https://example.org/issues/17))"
        trailer = " ([abcdef1](https://example.org/commit/abcdef123))"
        prose = f"재생 문제 {issue} 수정"
        body = "\n### Fixes\n\n* " + prose + trailer
        english = f"Fixed playback {issue} on startup"
        self.reply = json.dumps({"0": english})
        self.assertEqual(notes.bilingual(body, {}), body + "\n\n<!-- en -->\n**English**\n\n### Fixes\n\n* " + english + trailer)
        self.assertEqual(self.model_inputs, [[prose]])

    def test_duplicate_standalone_markers_fail_without_publishing(self):
        self.seed(FULL.replace(EN, " \t<!-- en -->  \n" + EN))
        git("push", "origin", "HEAD:refs/heads/" + BRANCH)
        with self.assertRaisesRegex(ValueError, "Multiple standalone"):
            notes.update(BRANCH, {})
        self.assertEqual(self.remote_git("rev-parse", BRANCH), git("rev-parse", "HEAD"))

    def test_every_project_version_preserves_historical_links(self):
        changelog = (SCRIPTS.parent / "CHANGELOG.md").read_text(encoding="utf-8")
        for part in changelog.split("\n## ")[1:]:
            title, body = part.split("\n", 1)
            if "skopevoj/spoti.pw" in title:
                continue
            with self.subTest(version=title):
                korean, rows, _, _ = notes.existing(body)
                rendered = ["* " + (item["scope"] or "") + item["text"] + item["links"]
                            for _, item in rows if item]
                self.assertEqual(rendered, [line for line in korean.splitlines() if line.startswith("* ")])

    def test_corrupt_snapshot_warns_and_clears_cache(self):
        self.seed(DOC + "\n\n<!-- en -->\n<!-- en -->" + OLDER)
        git("push", "origin", "HEAD:refs/heads/" + BRANCH)
        log = io.StringIO()
        with redirect_stderr(log):
            notes.main("snapshot")
        self.assertIn("Warning", log.getvalue())
        self.assertEqual(json.loads((Path(os.environ["RUNNER_TEMP"]) / "release-notes-en.json").read_text()), {})

    def test_dispatch_repairs_existing_release_once_without_gemini(self):
        self.seed(FULL)
        self.tag()
        self.seed(FULL.replace("Fixed playback", "Changed later on main"))
        del os.environ["GEMINI_API_KEY"]
        del os.environ["TAG_NAME"]
        Path("version.txt").write_text(VERSION + "\n", encoding="utf-8")
        notes.main("snapshot")
        notes.main("release")
        notes.main("release")
        self.assertEqual(self.patches, [TITLE + KO + "\n\n" + EN])
        self.assertEqual(self.remote_git("rev-parse", "main"), git("rev-parse", "HEAD"))

    def test_probe_uses_completed_main_after_korean_deduplication(self):
        korean = "\n\n### Fixes\n\n* 재생 수정"
        tagged = TITLE + korean + "\n* 재생 수정"
        completed = TITLE + korean + "\n\n<!-- en -->\n**English**\n\n### Fixes\n\n* Fixed playback"
        self.seed("# Changelog\n\n" + tagged + OLDER)
        self.tag()
        self.seed("# Changelog\n\n" + completed + OLDER)
        tip = git("rev-parse", "HEAD")
        del os.environ["GEMINI_API_KEY"]
        Path("version.txt").write_text(VERSION + "\n", encoding="utf-8")
        for published, patches in ((completed, []), (tagged, [completed])):
            with self.subTest(already_synced=published == completed):
                self.release_body = published
                notes.release("", {})
                self.assertEqual(self.patches, patches)
                self.assertEqual(self.model_inputs, [])
                self.assertEqual(self.remote_git("rev-parse", "main"), tip)

    def test_probe_rejects_untranslated_korean_drift_on_main(self):
        self.tag()
        self.seed(DOC + "\n* 추가" + OLDER)
        Path("version.txt").write_text(VERSION + "\n", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "Released Korean notes differ on main"):
            notes.release("", {})

    def test_only_probe_may_ignore_unpublished_release(self):
        self.release_body = None
        with self.assertRaises(HTTPError) as caught:
            notes.release(TAG, {})
        self.assertEqual(caught.exception.code, 404)
        Path("version.txt").write_text(VERSION + "\n", encoding="utf-8")
        notes.release(None, {})
        self.assertEqual(self.patches, [])
        self.assertEqual(self.model_inputs, [])

    def test_existing_cached_and_model_korean_not_accepted_as_english(self):
        body = "\n### Fixes\n\n* 색상 수정"
        bad = body + "\n\n<!-- en -->\n**English**\n\n### Fixes\n\n* Fixed 색상"
        self.reply = '{"0":"Fixed 색상"}'
        with self.assertRaisesRegex(ValueError, "Invalid or incomplete"):
            notes.bilingual(bad, {})
        self.reply = '{"0":"Fixed Chroma"}'
        with self.assertRaisesRegex(ValueError, "Invalid or incomplete"):
            notes.bilingual(body, {json.dumps([None, "색상 수정"], ensure_ascii=False): "수정"})
        self.reply = '{"0":"Fixed chromatic aberration"}'
        self.assertTrue(notes.bilingual(bad, {}).endswith("* Fixed chromatic aberration"))
