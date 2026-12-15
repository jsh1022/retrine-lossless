from __future__ import annotations

import importlib.util
import io
import json
import os
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError


SCRIPTS = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("translate_issue", SCRIPTS / "translate-issue.py")
mod = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(mod)


BUG_REPORT_KO = """### 작성 전 확인 / Before you file

- [x] 열린 이슈와 닫힌 이슈를 검색했고, 아직 제보되지 않았습니다. / I searched the open and closed issues and this isn't reported yet.
- [x] 최신 릴리스를 사용 중입니다 (모드 설정 → 모드 → 업데이트). / I'm on the newest release (Mod Settings → Mod → Updates).

### 모드 버전 / Mod version

1.0.1-beta.14

### Spotify 버전 / Spotify version

9.2.0

### 기기와 OS 버전 / Device and iOS version

iPhone 16 Pro, iOS 26.0

### 화면 / Look

재설계 / Redesign

### 설치 방법 / Installed with

AltStore / SideStore

### 무슨 일이 일어났고, 원래 어떻게 되어야 하나요? / What happens, and what you expected

Spotify 재생 화면에서 `SGRPlayerView` 가사를 누르면 멈춥니다. [문서](https://example.org/guide)를 참고했어요.

```objc
NSLog(@"freeze");
```

### 재현 방법 / Steps to reproduce

1. 곡 재생
2. 가사 버튼 누르기

### 스크린샷 또는 화면 녹화 / Screenshots or screen recording

<img width="300" alt="shot" src="https://github.com/user-attachments/assets/123" />
![extra](https://example.org/shot.png)

### 내 설정 (선택) / Your settings (optional)

_No response_   \n"""

FEATURE_REQUEST_EN = """### 작성 전 확인 / Before you file

- [x] 열린 이슈와 닫힌 이슈를 검색했고, 아직 제안되지 않았습니다. / I searched the open and closed issues and this isn't requested yet.

### 어떤 화면에 대한 제안인가요? / Which look is this for?

둘 다 / Both

### 원하는 기능과 이유 / What you'd like, and why

Please add an option to hide the lyrics button on the player screen.

### 스크린샷 또는 목업 / Screenshots or mockups

_No response_"""


def gemini_envelope(reply_text: str) -> dict:
    return {
        "candidates": [
            {
                "content": {
                    "parts": [
                        {"thought": True, "text": "internal reasoning"},
                        {"text": reply_text},
                    ]
                }
            }
        ]
    }


class TranslateIssueTests(unittest.TestCase):
    def setUp(self):
        env = patch.dict(
            os.environ,
            {
                "GITHUB_REPOSITORY": "oneulddu/Retrine",
                "GITHUB_TOKEN": "ghs_test_secret_token",
                "GEMINI_API_KEY": "gm_test_secret_key",
                "GEMINI_MODEL": "fixture-model",
                "GITHUB_EVENT_NAME": "",
                "GITHUB_EVENT_PATH": "",
                "ISSUE_NUMBER": "",
            },
            clear=False,
        )
        env.start()
        self.addCleanup(env.stop)

        self.issues: dict[int, dict] = {}
        self.pages: dict[int, list[dict]] = {}
        self.patches: list[tuple[int, dict]] = []
        self.gemini_inputs: list[dict] = []
        self.gemini_handler = None
        self.on_issue_get = None

        http_patch = patch.object(mod, "urlopen", side_effect=self.mock_http)
        http_patch.start()
        self.addCleanup(http_patch.stop)

    def add_issue(self, number: int, title: str, body, *, user_type="User", login="reporter", is_pr=False):
        issue = {
            "number": number,
            "title": title,
            "body": body,
            "user": {"type": user_type, "login": login},
        }
        if is_pr:
            issue["pull_request"] = {"url": f"https://api.github.com/repos/oneulddu/Retrine/pulls/{number}"}
        self.issues[number] = issue
        return issue

    def mock_http(self, req, timeout):
        url = req.full_url
        if url.startswith("https://generativelanguage.googleapis.com/"):
            self.assertEqual(
                url,
                "https://generativelanguage.googleapis.com/v1beta/models/fixture-model:generateContent",
            )
            self.assertEqual(req.get_header("X-goog-api-key"), "gm_test_secret_key")
            self.assertIsNone(req.get_header("Authorization"))
            payload = json.loads(req.data.decode("utf-8"))
            self.assertEqual(
                payload["generationConfig"],
                {"temperature": 0, "responseMimeType": "application/json"},
            )
            self.assertTrue(payload["systemInstruction"]["parts"][0]["text"])
            user_input = json.loads(payload["contents"][0]["parts"][0]["text"])
            self.gemini_inputs.append(user_input)
            if self.gemini_handler is None:
                raise AssertionError("Unexpected Gemini call")
            reply = self.gemini_handler(user_input)
            if isinstance(reply, Exception):
                raise reply
            data = gemini_envelope(reply if isinstance(reply, str) else json.dumps(reply, ensure_ascii=False))
            return io.BytesIO(json.dumps(data).encode("utf-8"))

        self.assertEqual(req.get_header("Authorization"), "Bearer ghs_test_secret_token")
        prefix = "https://api.github.com/repos/oneulddu/Retrine"
        self.assertTrue(url.startswith(prefix), url)
        path = url[len(prefix):]

        if path.startswith("/issues?"):
            page = int(path.split("page=")[-1])
            data = self.pages.get(page, [])
            return io.BytesIO(json.dumps(data).encode("utf-8"))

        if path.startswith("/issues/"):
            num = int(path.split("/")[-1])
            if req.get_method() == "PATCH":
                body = json.loads(req.data.decode("utf-8"))
                self.patches.append((num, body))
                if "title" in body:
                    self.issues[num]["title"] = body["title"]
                if "body" in body:
                    self.issues[num]["body"] = body["body"]
                return io.BytesIO(json.dumps(self.issues[num]).encode("utf-8"))
            if self.on_issue_get is not None:
                self.on_issue_get(num, self.issues[num])
            return io.BytesIO(json.dumps(self.issues[num]).encode("utf-8"))

        raise AssertionError(f"Unhandled URL: {url}")

    def test_korean_bug_report_strips_template_protects_spans_and_is_idempotent(self):
        self.add_issue(151, "[Bug] Spotify 재생이 멈춰요", BUG_REPORT_KO)

        def handler(inp):
            self.assertEqual(inp["title"], "Spotify 재생이 멈춰요")
            self.assertNotIn("Before you file", inp["body"])
            self.assertNotIn("1.0.1-beta.14", inp["body"])
            self.assertNotIn("9.2.0", inp["body"])
            self.assertNotIn("iPhone 16 Pro", inp["body"])
            self.assertNotIn("재설계 / Redesign", inp["body"])
            self.assertNotIn("AltStore / SideStore", inp["body"])
            self.assertNotIn("_No response_", inp["body"])
            self.assertNotIn("<img", inp["body"])
            self.assertNotIn("![extra]", inp["body"])
            self.assertIn("[[RETRINE_SPAN_0]]", inp["body"])
            self.assertIn("[[RETRINE_SPAN_1]]", inp["body"])
            self.assertIn("[[RETRINE_SPAN_2]]", inp["body"])
            self.assertNotIn("NSLog", inp["body"])
            self.assertNotIn("https://example.org/guide", inp["body"])
            return {
                "target": "en",
                "title": "Spotify playback freezes",
                "body": (
                    "Tapping lyrics on [[RETRINE_SPAN_0]] freezes Spotify playback. "
                    "I checked the [guide]([[RETRINE_SPAN_1]]).\n\n"
                    "[[RETRINE_SPAN_2]]\n\n"
                    "1. Play a track\n"
                    "2. Tap the lyrics button"
                ),
            }

        self.gemini_handler = handler
        status = mod.process_issue(151)
        self.assertEqual(status, "updated")
        self.assertEqual(len(self.gemini_inputs), 1)
        self.assertEqual(len(self.patches), 1)

        patched_num, patch_data = self.patches[0]
        self.assertEqual(patched_num, 151)
        self.assertEqual(patch_data["title"], "[Bug] Spotify 재생이 멈춰요 / Spotify playback freezes")

        updated_body = patch_data["body"]
        self.assertTrue(updated_body.startswith(BUG_REPORT_KO + "\n\n<!-- retrine-auto-translate:v1:"))
        self.assertIn("<details>\n<summary>English translation</summary>\n\n", updated_body)
        self.assertIn("`SGRPlayerView`", updated_body)
        self.assertIn("[guide](https://example.org/guide)", updated_body)
        self.assertIn('```objc\nNSLog(@"freeze");\n```', updated_body)
        self.assertTrue(updated_body.endswith("\n</details>\n<!-- /retrine-auto-translate -->"))

        # Lossless round-trip preserves exact trailing spaces and newline.
        stripped, existing_hash, existing_title_hash = mod.strip_auto_translate_block(updated_body)
        self.assertEqual(stripped, BUG_REPORT_KO)
        self.assertEqual(existing_hash, mod.compute_hash(patch_data["title"], BUG_REPORT_KO))
        self.assertEqual(existing_title_hash, mod.compute_title_hash(patch_data["title"]))

        # Second run triggers zero Gemini calls and zero PATCHes.
        self.gemini_handler = None
        self.assertEqual(mod.process_issue(151), "unchanged")
        self.assertEqual(len(self.patches), 1)

    def test_english_feature_request_translates_to_korean(self):
        self.add_issue(152, "[Feature Request] Add lyrics button toggle", FEATURE_REQUEST_EN)

        def handler(inp):
            self.assertEqual(inp["title"], "Add lyrics button toggle")
            self.assertEqual(
                inp["body"],
                "Please add an option to hide the lyrics button on the player screen.",
            )
            return {
                "target": "ko",
                "title": "가사 버튼 토글 추가",
                "body": "재생 화면에서 가사 버튼을 숨기는 옵션을 추가해 주세요.",
            }

        self.gemini_handler = handler
        self.assertEqual(mod.process_issue(152), "updated")
        _, patch_data = self.patches[0]
        self.assertEqual(
            patch_data["title"],
            "[Feature Request] Add lyrics button toggle / 가사 버튼 토글 추가",
        )
        self.assertIn("<summary>한국어 번역</summary>", patch_data["body"])
        self.assertIn("재생 화면에서 가사 버튼을 숨기는 옵션을 추가해 주세요.", patch_data["body"])

    def test_spanish_and_japanese_issues_route_to_english(self):
        cases = [
            (
                153,
                "La app se cierra al abrir letras",
                "Cuando abro las letras, la aplicación se cierra inmediatamente.",
                "App crashes when opening lyrics",
                "When I open lyrics, the application closes immediately.",
            ),
            (
                154,
                "歌詞を開くとアプリが落ちます",
                "再生画面で歌詞をタップすると強制終了します。",
                "App crashes when opening lyrics",
                "Tapping lyrics on the playback screen crashes the app.",
            ),
        ]
        for num, title, body, tr_title, tr_body in cases:
            with self.subTest(issue=num):
                self.add_issue(num, title, body)
                self.gemini_handler = lambda _, tt=tr_title, tb=tr_body: {
                    "target": "en",
                    "title": tt,
                    "body": tb,
                }
                self.assertEqual(mod.process_issue(num), "updated")
                self.assertEqual(self.issues[num]["title"], f"{title} / {tr_title}")
                self.assertIn("<summary>English translation</summary>", self.issues[num]["body"])

    def test_body_only_edit_omits_bilingual_title_and_patches_only_body(self):
        bilingual_title = "[Bug] 재생이 멈춰요 / Playback freezes"
        old_hash = mod.compute_hash(bilingual_title, "이전 내용")
        title_hash = mod.compute_title_hash(bilingual_title)
        # Simulate GitHub web edit converting newlines to CRLF while editing body.
        edited_body = (
            "새로운 설명입니다   \r\n"
            "\r\n"
            f"<!-- retrine-auto-translate:v1:{old_hash} title={title_hash} -->\r\n"
            "<details>\r\n"
            "<summary>English translation</summary>\r\n"
            "\r\n"
            "Old content\r\n"
            "\r\n"
            "</details>\r\n"
            "<!-- /retrine-auto-translate -->"
        )
        self.add_issue(155, bilingual_title, edited_body)

        def handler(inp):
            self.assertEqual(inp["title"], "")
            self.assertEqual(inp["body"], "새로운 설명입니다   ")
            return {"target": "en", "title": "", "body": "This is a new description"}

        self.gemini_handler = handler
        self.assertEqual(mod.process_issue(155), "updated")
        self.assertEqual(len(self.patches), 1)
        _, patch_data = self.patches[0]
        self.assertNotIn("title", patch_data)
        self.assertIn("body", patch_data)
        stripped, new_hash, new_title_hash = mod.strip_auto_translate_block(patch_data["body"])
        self.assertEqual(stripped, "새로운 설명입니다   ")
        self.assertEqual(new_hash, mod.compute_hash(bilingual_title, "새로운 설명입니다   "))
        self.assertEqual(new_title_hash, title_hash)

    def test_title_only_and_boilerplate_only_issues(self):
        # Empty body (None) with Korean title: no leading \n\n and no empty <details>.
        self.add_issue(156, "[Bug][iOS] 재생이 안 돼요", None)
        self.gemini_handler = lambda inp: (
            self.assertEqual(inp, {"title": "재생이 안 돼요", "body": ""})
            or {"target": "en", "title": "Playback does not work", "body": ""}
        )
        self.assertEqual(mod.process_issue(156), "updated")
        self.assertEqual(
            self.issues[156]["title"],
            "[Bug][iOS] 재생이 안 돼요 / Playback does not work",
        )
        expected_hash = mod.compute_hash(self.issues[156]["title"], "")
        expected_th = mod.compute_title_hash(self.issues[156]["title"])
        self.assertEqual(
            self.issues[156]["body"],
            f"<!-- retrine-auto-translate:v1:{expected_hash} title={expected_th} -->\n<!-- /retrine-auto-translate -->",
        )
        # Re-running is idempotent.
        self.gemini_handler = None
        self.assertEqual(mod.process_issue(156), "unchanged")

        # Boilerplate-only body with Korean title: appends empty cache marker after \n\n.
        boilerplate_only = "### 설치 방법 / Installed with\n\nTrollStore\n\n### 내 설정 (선택) / Your settings (optional)\n\n_No response_"
        self.add_issue(157, "[Bug] 크래시", boilerplate_only)
        self.gemini_handler = lambda inp: (
            self.assertEqual(inp, {"title": "크래시", "body": ""})
            or {"target": "en", "title": "Crash", "body": ""}
        )
        self.assertEqual(mod.process_issue(157), "updated")
        h157 = mod.compute_hash("[Bug] 크래시 / Crash", boilerplate_only)
        th157 = mod.compute_title_hash("[Bug] 크래시 / Crash")
        self.assertEqual(
            self.issues[157]["body"],
            f"{boilerplate_only}\n\n<!-- retrine-auto-translate:v1:{h157} title={th157} -->\n<!-- /retrine-auto-translate -->",
        )

        # Untranslatable title + boilerplate-only body: nothing to translate -> zero calls, zero PATCHes.
        self.add_issue(158, "[Bug] 12345", boilerplate_only)
        self.gemini_handler = None
        patches_before = len(self.patches)
        self.assertEqual(mod.process_issue(158), "unchanged")
        self.assertEqual(len(self.patches), patches_before)

    def test_title_length_limit_and_identical_proper_noun(self):
        long_korean = "[Bug] " + ("가" * 220)
        translated_long = "Playback stops unexpectedly whenever the user switches back from another audio application"
        paired = mod.format_paired_title(long_korean, "가" * 220, translated_long)
        self.assertTrue(paired.startswith(long_korean + " / "))
        self.assertLessEqual(len(paired), 256)
        self.assertTrue(paired.endswith("…"))

        # Remaining budget < 10 -> do not modify title and never truncate original title.
        almost_max = "[Bug] " + ("가" * 244)  # len = 250, prefix+sep = 253, budget = 3 < 10
        self.assertEqual(mod.format_paired_title(almost_max, "가" * 244, "Playback stops"), almost_max)

        # Identical proper noun -> skip modifying title.
        self.assertEqual(mod.format_paired_title("[Bug] Spotify", "Spotify", "spotify"), "[Bug] Spotify")

    def test_malformed_duplicate_and_nonterminal_markers_skip_safely(self):
        valid_block = (
            "원본 본문\n\n"
            "<!-- retrine-auto-translate:v1:0123456789abcdef title=fedcba9876543210 -->\n"
            "<details>\n<summary>English translation</summary>\n\nTranslated\n\n</details>\n"
            "<!-- /retrine-auto-translate -->"
        )
        bad_bodies = {
            "nonterminal_text": valid_block + "\n사용자가 아래에 추가한 글",
            "nonterminal_newline": valid_block + "\n",
            "duplicate_start": "<!-- retrine-auto-translate:v1:0123456789abcdef title=fedcba9876543210 -->\n\n" + valid_block,
            "duplicate_end": valid_block + "\n<!-- /retrine-auto-translate -->",
            "unclosed_start": "본문\n\n<!-- retrine-auto-translate:v1:0123456789abcdef title=fedcba9876543210 -->\n<details>",
            "malformed_hash": valid_block.replace("0123456789abcdef", "not-a-hex-hash!!"),
            "missing_title_hash": valid_block.replace(" title=fedcba9876543210", ""),
            "missing_separator": valid_block.replace("원본 본문\n\n", "원본 본문\n"),
            "orphan_end": "본문\n\n<!-- /retrine-auto-translate -->",
        }
        for name, body in bad_bodies.items():
            with self.subTest(case=name):
                self.add_issue(200, "[Bug] 테스트", body)
                self.gemini_handler = None
                log = io.StringIO()
                with redirect_stderr(log):
                    self.assertEqual(mod.process_issue(200), "skipped")
                self.assertIn("Skipping #200", log.getvalue())
                self.assertEqual(self.patches, [])

    def test_pre_patch_stale_write_check_aborts_when_issue_changed(self):
        self.add_issue(160, "[Bug] 재생 오류", "재생이 안 됩니다.")
        get_count = 0

        def mutate_on_second_get(num, issue):
            nonlocal get_count
            get_count += 1
            if get_count == 2:
                issue["body"] = "재생이 안 됩니다. 추가 설명!"

        self.on_issue_get = mutate_on_second_get
        self.gemini_handler = lambda _: {
            "target": "en",
            "title": "Playback error",
            "body": "Playback does not work.",
        }
        log = io.StringIO()
        with redirect_stderr(log):
            status = mod.process_issue(160)
        self.assertEqual(status, "stale")
        self.assertIn("changed during translation", log.getvalue())
        self.assertEqual(self.patches, [])

    def test_fail_closed_output_validation_rejects_unsafe_or_invalid_replies(self):
        base_body = "재생 문제입니다. [문서](https://example.org/docs) `code` @oneulddu"
        bad_replies = [
            ("raw_html_script", {"target": "en", "title": "Bug", "body": "Issue <script>alert(1)</script> [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"}),
            ("raw_html_details", {"target": "en", "title": "Bug", "body": "Issue </details> [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"}),
            ("html_comment", {"target": "en", "title": "Bug", "body": "Issue <!-- hi --> [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"}),
            ("event_handler", {"target": "en", "title": "Bug", "body": "Issue onclick=alert(1) [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"}),
            ("javascript_uri", {"target": "en", "title": "Bug", "body": "Issue javascript:alert(1) [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"}),
            ("vbscript_uri", {"target": "en", "title": "Bug", "body": "Issue vbscript:msgbox(1) [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"}),
            ("data_uri", {"target": "en", "title": "Bug", "body": "Issue data:text/html,hi [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"}),
            ("forbidden_term_body", {"target": "en", "title": "Bug", "body": "Fixed Chroma bug [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"}),
            ("forbidden_term_title", {"target": "en", "title": "chroma crash", "body": "Issue [docs]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]]"}),
            ("invented_url", {"target": "en", "title": "Bug", "body": "See https://evil.example [docs]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]]"}),
            ("invented_image", {"target": "en", "title": "Bug", "body": "![pwn]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]]"}),
            ("invented_link", {"target": "en", "title": "Bug", "body": "[click](/etc/passwd) [docs]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]]"}),
            ("link_to_code_span", {"target": "en", "title": "Bug", "body": "[click]([[RETRINE_SPAN_1]]) [[RETRINE_SPAN_0]]"}),
            ("invented_mention", {"target": "en", "title": "Bug", "body": "Ping @admin [docs]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]]"}),
            ("missing_placeholder", {"target": "en", "title": "Bug", "body": "Only [docs]([[RETRINE_SPAN_0]])"}),
            ("extra_placeholder", {"target": "en", "title": "Bug", "body": "[docs]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]] [[RETRINE_SPAN_99]]"}),
            ("title_newline", {"target": "en", "title": "Line1\nLine2", "body": "[docs]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]]"}),
            ("en_with_hangul", {"target": "en", "title": "Playback 오류", "body": "[docs]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]]"}),
            ("ko_source_to_ko", {"target": "ko", "title": "버그", "body": "재생 문제 [문서]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]]"}),
            ("duplicate_json_key", '{"target":"en","target":"ko","title":"Bug","body":"[docs]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]]"}'),
            ("extra_json_key", {"target": "en", "title": "Bug", "body": "[docs]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]]", "extra": "x"}),
            ("invalid_json", "not json at all"),
        ]
        for name, reply in bad_replies:
            with self.subTest(case=name):
                self.add_issue(170, "[Bug] 재생 오류", base_body)
                self.gemini_handler = lambda _, r=reply: r
                with self.assertRaises(ValueError):
                    mod.process_issue(170)
                self.assertEqual(self.patches, [])

        # Confirm valid output with preserved @oneulddu and "chromatic aberration" succeeds.
        self.add_issue(171, "[Bug] 색수차 문제", base_body)
        self.gemini_handler = lambda _: {
            "target": "en",
            "title": "Chromatic aberration issue",
            "body": "Playback issue with chromatic aberration. [Docs]([[RETRINE_SPAN_0]]) [[RETRINE_SPAN_1]] @oneulddu",
        }
        self.assertEqual(mod.process_issue(171), "updated")

    def test_korean_target_without_hangul_is_rejected(self):
        self.add_issue(172, "[Bug] Playback stops", "The app freezes when I switch playlists quickly.")
        self.gemini_handler = lambda _: {
            "target": "ko",
            "title": "Playback stops",
            "body": "The app freezes when I switch playlists quickly.",
        }
        with self.assertRaisesRegex(ValueError, "no Hangul"):
            mod.process_issue(172)
        self.assertEqual(self.patches, [])

    def test_technical_korean_with_english_identifiers_not_routed_to_korean(self):
        self.add_issue(
            173,
            "[Bug] SGRPlayerViewController 크래시",
            "SGRPlayerViewController에서 AVPlayerItemDidPlayToEndTimeNotification 호출 시 크래시가 발생합니다.",
        )
        self.gemini_handler = lambda _: {
            "target": "ko",
            "title": "SGRPlayerViewController 크래시",
            "body": "SGRPlayerViewController에서 AVPlayerItemDidPlayToEndTimeNotification 호출 시 크래시가 발생합니다.",
        }
        with self.assertRaisesRegex(ValueError, "Korean source prose"):
            mod.process_issue(173)
        self.assertEqual(self.patches, [])

    def test_restored_span_breakout_or_marker_forgery_skips_fail_closed(self):
        cases = [
            ("closing_details_in_code", "예시입니다:\n```html\n</details>\n```"),
            ("start_marker_in_code", "예시입니다:\n```html\n<!-- retrine-auto-translate:v1:0123456789abcdef -->\n```"),
            ("end_marker_in_code", "예시입니다:\n```html\n<!-- /retrine-auto-translate -->\n```"),
        ]
        for name, body in cases:
            with self.subTest(case=name):
                self.add_issue(180, "[Bug] 마크다운 예시", body)
                self.gemini_handler = lambda _: {
                    "target": "en",
                    "title": "Markdown example",
                    "body": "Here is an example:\n[[RETRINE_SPAN_0]]",
                }
                log = io.StringIO()
                with redirect_stderr(log):
                    self.assertEqual(mod.process_issue(180), "skipped")
                self.assertIn("Skipping #180", log.getvalue())
                self.assertEqual(self.patches, [])

    def test_gemini_retry_on_429_and_5xx_with_clamped_retry_after(self):
        self.add_issue(190, "[Bug] 일시 오류", "다시 시도해 주세요.")
        attempts = 0

        def flaky(_):
            nonlocal attempts
            attempts += 1
            if attempts == 1:
                raise HTTPError(
                    "https://generativelanguage.googleapis.com/v1beta/models/fixture-model:generateContent",
                    429,
                    "Too Many Requests",
                    {"Retry-After": "999"},
                    None,
                )
            return {"target": "en", "title": "Transient error", "body": "Please try again."}

        self.gemini_handler = flaky
        with patch.object(mod.time, "sleep") as sleep_mock:
            self.assertEqual(mod.process_issue(190), "updated")
        sleep_mock.assert_called_once_with(mod.MAX_RETRY_AFTER_SECONDS)
        self.assertEqual(mod.parse_retry_after({"Retry-After": "not-a-number"}), 1)
        self.assertEqual(mod.parse_retry_after({"Retry-After": "-5"}), 1)

    def test_pr_and_bot_issues_are_skipped(self):
        self.add_issue(191, "[Bug] PR title", "본문", is_pr=True)
        self.add_issue(192, "[Bug] Bot type", "본문", user_type="Bot", login="helper")
        self.add_issue(193, "[Bug] Bot suffix", "본문", user_type="User", login="dependabot[bot]")
        self.gemini_handler = None
        for num in (191, 192, 193):
            with redirect_stderr(io.StringIO()):
                self.assertEqual(mod.process_issue(num), "skipped")
        self.assertEqual(self.patches, [])

    def test_event_mode_and_dispatch_validation(self):
        with tempfile.TemporaryDirectory() as tmp:
            event_file = Path(tmp) / "event.json"
            event_file.write_text(json.dumps({"issue": {"number": 195}}), encoding="utf-8")
            self.add_issue(195, "[Bug] 이벤트 테스트", "테스트 본문입니다.")
            self.gemini_handler = lambda _: {
                "target": "en",
                "title": "Event test",
                "body": "This is a test body.",
            }
            with patch.dict(os.environ, {"GITHUB_EVENT_NAME": "issues", "GITHUB_EVENT_PATH": str(event_file)}):
                mod.main()
            self.assertEqual(self.issues[195]["title"], "[Bug] 이벤트 테스트 / Event test")

            # Reject boolean issue number in event payload.
            event_file.write_text(json.dumps({"issue": {"number": True}}), encoding="utf-8")
            with patch.dict(os.environ, {"GITHUB_EVENT_NAME": "issues", "GITHUB_EVENT_PATH": str(event_file)}):
                with self.assertRaises(ValueError):
                    mod.main()

        for bad in ("0", "-1", "12; echo pwn", "abc", "1.5"):
            with self.subTest(issue_number=bad):
                with patch.dict(os.environ, {"GITHUB_EVENT_NAME": "workflow_dispatch", "ISSUE_NUMBER": bad}):
                    with self.assertRaisesRegex(ValueError, "Invalid ISSUE_NUMBER"):
                        mod.main()

    def test_backfill_paginates_skips_prs_and_isolates_failures(self):
        # Page 1 has 100 items: 98 PRs + 1 failing issue (#301) + 1 bot issue (#302).
        page1 = [
            {"number": 1000 + i, "pull_request": {}, "user": {"type": "User", "login": "u"}}
            for i in range(98)
        ]
        i301 = self.add_issue(301, "[Bug] 실패 이슈", "잘못된 응답 테스트")
        i302 = self.add_issue(302, "[Bug] 봇 이슈", "건너뜀", user_type="Bot", login="github-actions[bot]")
        page1.extend([i301, i302])

        # Page 2 has 1 valid issue (#303).
        i303 = self.add_issue(303, "[Bug] 성공 이슈", "정상 번역 테스트")
        self.pages = {1: page1, 2: [i303]}

        def handler(inp):
            if inp["title"] == "실패 이슈":
                return "broken json"
            return {"target": "en", "title": "Success issue", "body": "Normal translation test"}

        self.gemini_handler = handler
        log = io.StringIO()
        with patch.dict(os.environ, {"GITHUB_EVENT_NAME": "workflow_dispatch", "ISSUE_NUMBER": ""}):
            with redirect_stderr(log):
                with self.assertRaisesRegex(RuntimeError, r"Failed to translate 1 issue\(s\): \[301\]"):
                    mod.main()

        # Issue #303 on page 2 was still translated despite #301 failing on page 1.
        self.assertEqual(self.issues[303]["title"], "[Bug] 성공 이슈 / Success issue")
        self.assertNotIn("gm_test_secret_key", log.getvalue())
        self.assertNotIn("ghs_test_secret_token", log.getvalue())

    def test_latin_title_pair_body_edit_skips_title_via_title_hash(self):
        # CR-1: Spanish/English Latin pair edited in body must not duplicate " / ...".
        self.add_issue(401, "Error al abrir letras", "Primera descripción del problema.")
        self.gemini_handler = lambda inp: {
            "target": "en",
            "title": "Error opening lyrics",
            "body": "First problem description.",
        }
        self.assertEqual(mod.process_issue(401), "updated")
        paired_title = "Error al abrir letras / Error opening lyrics"
        self.assertEqual(self.issues[401]["title"], paired_title)

        # Simulate user editing only the body while keeping the paired Latin title.
        self.issues[401]["body"] = self.issues[401]["body"].replace(
            "Primera descripción del problema.",
            "Segunda descripción actualizada.",
        )

        def body_only_handler(inp):
            self.assertEqual(inp["title"], "")
            self.assertEqual(inp["body"], "Segunda descripción actualizada.")
            return {"target": "en", "title": "", "body": "Second updated description."}

        self.gemini_handler = body_only_handler
        self.patches.clear()
        self.assertEqual(mod.process_issue(401), "updated")
        self.assertEqual(len(self.patches), 1)
        self.assertNotIn("title", self.patches[0][1])
        self.assertEqual(self.issues[401]["title"], paired_title)
        self.assertIn("Second updated description.", self.issues[401]["body"])

    def test_technical_korean_slash_titles_are_translated_and_unmarked_bilingual_not_duplicated(self):
        # CR-2 / HR-3: no heuristic skipping; slash-containing Korean titles are sent to Gemini.
        self.assertFalse(hasattr(mod, "is_bilingual_title"))
        cases = [
            (402, "[Bug] CarPlay / 가사 화면 멈춤", "CarPlay / Lyrics screen freezes"),
            (403, "[Bug] Apple Music / 재생 중 멈춤", "Apple Music / Freezes during playback"),
            (404, "[Bug] Now Playing / 가사 화면 멈춤", "Now Playing / Lyrics screen freezes"),
            (405, "[Bug] Liked Songs / 보관함 정렬 오류", "Liked Songs / Library sort error"),
        ]
        for num, raw_title, translated in cases:
            with self.subTest(title=raw_title):
                core = raw_title.removeprefix("[Bug] ")
                self.add_issue(num, raw_title, "가사 화면이 멈춥니다.")
                self.gemini_handler = lambda inp, c=core, tt=translated: (
                    self.assertEqual(inp["title"], c)
                    or {"target": "en", "title": tt, "body": "The lyrics screen freezes."}
                )
                self.assertEqual(mod.process_issue(num), "updated")
                self.assertEqual(self.issues[num]["title"], f"{raw_title} / {translated}")

        # Unmarked one-word bilingual title: Gemini returns "" -> no duplicate third half.
        self.add_issue(406, "[Bug] 크래시 / Crash", "앱이 갑자기 종료됩니다.")
        self.gemini_handler = lambda inp: (
            self.assertEqual(inp["title"], "크래시 / Crash")
            or {"target": "en", "title": "", "body": "The app closes unexpectedly."}
        )
        self.assertEqual(mod.process_issue(406), "updated")
        self.assertEqual(self.issues[406]["title"], "[Bug] 크래시 / Crash")

        # Even if Gemini echoes an existing segment ("Crash"), format_paired_title avoids duplication.
        self.add_issue(407, "[Bug] 크래시 / Crash", "앱이 갑자기 종료됩니다.")
        self.gemini_handler = lambda _: {
            "target": "en",
            "title": "Crash",
            "body": "The app closes unexpectedly.",
        }
        self.assertEqual(mod.process_issue(407), "updated")
        self.assertEqual(self.issues[407]["title"], "[Bug] 크래시 / Crash")

        # Unmarked bilingual title with English body routed to Korean works when Gemini returns title="".
        self.add_issue(408, "[Bug] 재생이 멈춰요 / Playback freezes", "Please fix this crash.")
        self.gemini_handler = lambda _: {
            "target": "ko",
            "title": "",
            "body": "이 크래시를 수정해 주세요.",
        }
        self.assertEqual(mod.process_issue(408), "updated")
        self.assertEqual(self.issues[408]["title"], "[Bug] 재생이 멈춰요 / Playback freezes")

    def test_rejects_reference_style_blockquote_shortcut_and_allows_task_lists(self):
        # HR-1: reject reference defs (incl. blockquotes/lists), ref uses, shortcut refs to source defs,
        # relative/empty/titled inline links, and autolinks; allow task-list checkboxes + protected links.
        base_body = "재생 문제입니다. [문서](https://example.org/docs) `code`"
        bad_bodies = [
            ("ref_def_relative", "Issue [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]\n\n[ref]: /etc/passwd"),
            ("ref_def_nextline", "Issue [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]\n\n[x]:\n/rel"),
            ("ref_def_bq_nextline", "Issue [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]\n\n> [x]:\n> /rel"),
            ("ref_def_blockquote", "Issue [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]\n\n> [x]: /rel"),
            ("ref_def_nested_bq", "Issue [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]\n\n> > [x]: /rel"),
            ("ref_def_list_item", "Issue [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]\n\n- [x]: /rel"),
            ("ref_def_ordered_list", "Issue [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]\n\n1. [x]: /rel"),
            ("ref_def_placeholder", "Issue [[RETRINE_SPAN_1]]\n\n[ref]: [[RETRINE_SPAN_0]]"),
            ("ref_use_full", "See [click][ref] [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"),
            ("ref_use_spaced", "See [click] [ref] [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"),
            ("ref_use_collapsed", "See [click][] [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"),
            ("relative_inline", "See [guide](guide.md) [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"),
            ("empty_inline", "See [guide]() [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"),
            ("titled_inline", 'See [guide]([[RETRINE_SPAN_0]] "extra") [[RETRINE_SPAN_1]]'),
            ("autolink_mailto", "Contact <mailto:a@example.org> [[RETRINE_SPAN_0]] [[RETRINE_SPAN_1]]"),
        ]
        for name, bad_body in bad_bodies:
            with self.subTest(case=name):
                self.add_issue(410, "[Bug] 링크 오류", base_body)
                self.gemini_handler = lambda _, b=bad_body: {
                    "target": "en",
                    "title": "Link error",
                    "body": b,
                }
                with self.assertRaises(ValueError):
                    mod.process_issue(410)
                self.assertEqual(self.patches, [])

        # Shortcut reference link matching a source_body reference definition (same-line or next-line) fails closed.
        for case_name, src_with_def in (
            ("same_line_bq", "> [secret]: /admin\n\n여기를 눌러보세요."),
            ("next_line_plain", "[secret]:\n/admin\n\n여기를 눌러보세요."),
            ("next_line_bq", "> [secret]:\n> /admin\n\n여기를 눌러보세요."),
        ):
            with self.subTest(shortcut_case=case_name):
                self.add_issue(412, "[Bug] 단축 링크", src_with_def)
                self.gemini_handler = lambda _: {
                    "target": "en",
                    "title": "Shortcut link",
                    "body": "Click [secret] here.",
                }
                with self.assertRaisesRegex(ValueError, "shortcut reference link"):
                    mod.process_issue(412)
                self.assertEqual(self.patches, [])

        # Task-list checkbox followed by a protected inline link passes cleanly.
        task_body = "- [x] See [docs](https://example.com)\n- [ ] Check [guide](https://example.com/g)"
        self.add_issue(411, "[Bug] Check list", task_body)
        self.gemini_handler = lambda _: {
            "target": "ko",
            "title": "체크 리스트",
            "body": "- [x] [문서]([[RETRINE_SPAN_0]]) 확인\n- [ ] [가이드]([[RETRINE_SPAN_1]]) 점검",
        }
        self.assertEqual(mod.process_issue(411), "updated")
        self.assertIn("- [x] [문서](https://example.com) 확인", self.issues[411]["body"])

    def test_deleted_body_removes_obsolete_details_without_gemini(self):
        # HR-2: when user deletes body prose on a translated issue, obsolete <details> is removed.
        title = "Error al abrir letras / Error opening lyrics"
        old_digest = mod.compute_hash(title, "Texto original")
        title_hash = mod.compute_title_hash(title)
        stale_details = (
            f"<!-- retrine-auto-translate:v1:{old_digest} title={title_hash} -->\n"
            "<details>\n<summary>English translation</summary>\n\nOriginal text\n\n</details>\n"
            "<!-- /retrine-auto-translate -->"
        )
        # User deleted source body, leaving only the old <details> block (with title_hash matching).
        self.add_issue(420, title, stale_details)
        self.gemini_handler = None  # Zero Gemini calls allowed.
        self.assertEqual(mod.process_issue(420), "updated")
        expected_new_digest = mod.compute_hash(title, "")
        self.assertEqual(
            self.issues[420]["body"],
            f"<!-- retrine-auto-translate:v1:{expected_new_digest} title={title_hash} -->\n<!-- /retrine-auto-translate -->",
        )
        self.assertNotIn("<details>", self.issues[420]["body"])
        # Re-running is idempotent with zero calls.
        self.assertEqual(mod.process_issue(420), "unchanged")

        # Title changed to untranslatable while body deleted -> removes terminal block entirely.
        edited_title = "[Bug] 12345"
        old_title_hash = mod.compute_title_hash("[Bug] 이전 제목 / Previous title")
        old_digest2 = mod.compute_hash("[Bug] 이전 제목 / Previous title", "이전 본문")
        stale_body2 = (
            "### 내 설정 (선택) / Your settings (optional)\n\n_No response_\n\n"
            f"<!-- retrine-auto-translate:v1:{old_digest2} title={old_title_hash} -->\n"
            "<details>\n<summary>English translation</summary>\n\nOld body\n\n</details>\n"
            "<!-- /retrine-auto-translate -->"
        )
        self.add_issue(421, edited_title, stale_body2)
        self.gemini_handler = None
        self.assertEqual(mod.process_issue(421), "updated")
        self.assertEqual(
            self.issues[421]["body"],
            "### 내 설정 (선택) / Your settings (optional)\n\n_No response_",
        )

    def test_forbidden_term_inside_restored_span_fails_closed(self):
        # HR-4: forbidden term hidden inside a protected code or URL span fails closed.
        cases = [
            (430, "[Bug] `Chroma` 오류", "설명입니다.", "[[RETRINE_SPAN_0]] error", "Description."),
            (431, "[Bug] 링크 오류", "참고 https://example.org/chroma/guide", "Link error", "See [[RETRINE_SPAN_0]]"),
        ]
        for num, title, body, tr_title, tr_body in cases:
            with self.subTest(issue=num):
                self.add_issue(num, title, body)
                self.gemini_handler = lambda _, tt=tr_title, tb=tr_body: {
                    "target": "en",
                    "title": tt,
                    "body": tb,
                }
                with self.assertRaisesRegex(ValueError, "forbidden term"):
                    mod.process_issue(num)
                self.assertEqual(self.patches, [])
                self.assertEqual(self.issues[num]["title"], title)
                self.assertEqual(self.issues[num]["body"], body)

    def test_crlf_fenced_code_block_preserved_byte_for_byte(self):
        # HR-5: CRLF inside fenced code blocks must survive extraction and restoration verbatim.
        crlf_code = '```objc\r\nNSLog(@"line1");\r\n\r\nNSLog(@"line2");\r\n```'
        body = (
            "### 무슨 일이 일어났고, 원래 어떻게 되어야 하나요? / What happens, and what you expected\r\n"
            "\r\n"
            "가사가 멈춥니다.\r\n"
            "\r\n"
            + crlf_code
            + "\r\n"
        )
        self.add_issue(440, "[Bug] 줄바꿈 유지", body)
        self.gemini_handler = lambda _: {
            "target": "en",
            "title": "Preserve line endings",
            "body": "Lyrics freeze.\n\n[[RETRINE_SPAN_0]]",
        }
        self.assertEqual(mod.process_issue(440), "updated")
        updated_body = self.issues[440]["body"]
        translation_part = updated_body.split("<summary>English translation</summary>", 1)[1]
        self.assertIn(crlf_code, translation_part)

    def test_title_truncation_never_slices_or_trims_protected_url_or_code_span(self):
        # HR-6: protected URL/code spans in title are atomic and never stripped during 256-char truncation.
        raw_long = "[Bug] " + ("가" * 215)  # len = 221, prefix "raw / " = 224, budget = 32
        spans = [mod.Span(kind="url", text="https://example.org/issues/999999")]
        # Prefix prose "Fix crash on " (13 chars) fits cleanly before URL (33 chars).
        paired = mod.format_paired_title(
            raw_long,
            "가" * 215,
            "Fix crash on [[RETRINE_SPAN_0]] in player",
            spans,
        )
        self.assertEqual(paired, raw_long + " / Fix crash on…")
        self.assertLessEqual(len(paired), 256)
        self.assertNotIn("https://", paired)

        # Too-short prefix ("See ", 3 chars) before unslicable URL -> omit title suffix entirely.
        omitted = mod.format_paired_title(
            raw_long,
            "가" * 215,
            "See [[RETRINE_SPAN_0]]",
            spans,
        )
        self.assertEqual(omitted, raw_long)

        # URL ending in "/docs/" as final kept token preserves trailing slash verbatim and uses " …".
        docs_url = "https://example.org/docs/"  # len = 25
        # "See " (4) + docs_url (25) + " …" (2) = 31 <= budget 31
        raw_exact = "[Bug] " + ("가" * 216)  # len = 222, prefix = 225, budget = 31
        docs_spans = [mod.Span(kind="url", text=docs_url)]
        kept_docs = mod.format_paired_title(
            raw_exact,
            "가" * 216,
            "See [[RETRINE_SPAN_0]] for more troubleshooting steps",
            docs_spans,
        )
        self.assertEqual(kept_docs, raw_exact + f" / See {docs_url} …")
        self.assertLessEqual(len(kept_docs), 256)
        self.assertIn(docs_url, kept_docs)

        # Inline code span that fits completely is kept whole while trailing prose is trimmed.
        code_spans = [mod.Span(kind="code", text="`SGRView`")]
        kept_code = mod.format_paired_title(
            raw_long,
            "가" * 215,
            "Fix [[RETRINE_SPAN_0]] crash when opening lyrics view",
            code_spans,
        )
        self.assertIn("`SGRView`", kept_code)
        self.assertTrue(kept_code.endswith("…"))
        self.assertLessEqual(len(kept_code), 256)

    def test_exact_template_stripping_preserves_user_slash_headings_and_checklists(self):
        # HR-7: no generic slash heuristic; user headings/checklists with Korean+English stay intact.
        self.assertFalse(hasattr(mod, "_is_ko_en_slash_pair"))
        body = (
            "### Playback / Downloads\n\n"
            "- [ ] Clear cache / restart\n\n"
            "### CarPlay / 재생 중 멈춤\n\n"
            "- [ ] CarPlay / 재생 화면 확인\n\n"
            "### 스크린샷이나 목업 / Screenshots or mockups\n\n"
            "_No response_\n\n"
            "### 내 설정 (선택) / Your settings (optional)\n\n"
            "실제 설명과 _No response_ 인용"
        )
        extracted = mod.extract_translatable_body(body)
        self.assertIn("### Playback / Downloads", extracted)
        self.assertIn("- [ ] Clear cache / restart", extracted)
        self.assertIn("### CarPlay / 재생 중 멈춤", extracted)
        self.assertIn("- [ ] CarPlay / 재생 화면 확인", extracted)
        self.assertNotIn("스크린샷이나 목업", extracted)
        self.assertNotIn("내 설정 (선택)", extracted)
        self.assertIn("실제 설명과 _No response_ 인용", extracted)

    def test_placeholder_only_model_reply_is_rejected(self):
        # HR-8: model returning only placeholders when source had prose must fail closed.
        self.add_issue(450, "[Bug] `SGRView` 크래시", "재생 중 `SGRView` 오류 발생")
        self.gemini_handler = lambda _: {
            "target": "en",
            "title": "[[RETRINE_SPAN_0]]",
            "body": "Error in [[RETRINE_SPAN_1]]",
        }
        with self.assertRaisesRegex(ValueError, "no prose outside placeholders"):
            mod.process_issue(450)
        self.assertEqual(self.patches, [])

        self.gemini_handler = lambda _: {
            "target": "en",
            "title": "[[RETRINE_SPAN_0]] crash",
            "body": "[[RETRINE_SPAN_1]]",
        }
        with self.assertRaisesRegex(ValueError, "no prose outside placeholders"):
            mod.process_issue(450)
        self.assertEqual(self.patches, [])

    def test_title_only_noop_writes_cache_marker_to_prevent_repeat_gemini_calls(self):
        # HR-9 / N-3: identical proper noun title writes empty cache marker so backfill is idempotent.
        self.add_issue(460, "[Bug] Spotify", "")
        self.gemini_handler = lambda _: {"target": "ko", "title": "Spotify", "body": ""}
        self.assertEqual(mod.process_issue(460), "updated")
        self.assertEqual(len(self.patches), 1)
        self.assertNotIn("title", self.patches[0][1])
        self.assertIn("<!-- retrine-auto-translate:v1:", self.issues[460]["body"])
        self.assertNotIn("<details>", self.issues[460]["body"])

        # Subsequent run hits cache hash with zero Gemini calls and zero PATCHes.
        self.gemini_handler = None
        self.assertEqual(mod.process_issue(460), "unchanged")
        self.assertEqual(len(self.patches), 1)

    def test_benign_metadata_data_and_only_equals_pass_while_real_payloads_fail(self):
        # N-1: benign prose passes; all RFC 2397 data: URIs and DOM event handlers fail closed (zero PATCH).
        self.add_issue(470, "[Bug] 로그 메타데이터", "크래시 메타데이터 첨부 및 로그 데이터 확인, only = one, once = 2")
        self.gemini_handler = lambda _: {
            "target": "en",
            "title": "Log metadata",
            "body": "Crash metadata: attached.\nLog data: see below.\nCondition: only = one, once = 2.",
        }
        self.assertEqual(mod.process_issue(470), "updated")

        self.patches.clear()
        for name, bad in (
            ("data_charset", "See data:;charset=utf-8,hello"),
            ("data_base64", "See data:;base64,SGVsbG8="),
            ("data_comma", "See data:,hello"),
            ("data_media", "See data:image/svg+xml,abc"),
            ("data_html", "See data:text/html,hi"),
            ("javascript_uri", "See javascript:alert(1)"),
            ("vbscript_uri", "See vbscript:msgbox(1)"),
            ("onreadystatechange", "Trigger onreadystatechange=alert(1)"),
            ("onreadystatechange_newline", "Trigger onreadystatechange\n= alert(1)"),
            ("onclick_newline", "Trigger onclick\n=1"),
            ("only_newline", "Trigger only\n=1"),
            ("onerror_handler", "Trigger onerror = alert(1)"),
            ("oncustom_handler", "Trigger oncustom=1"),
            ("only_no_space", "Trigger only=1"),
        ):
            with self.subTest(case=name):
                self.add_issue(471, "[Bug] 테스트", "본문 테스트")
                self.gemini_handler = lambda _, b=bad: {"target": "en", "title": "Test", "body": b}
                with self.assertRaises(ValueError):
                    mod.process_issue(471)
                self.assertEqual(self.patches, [])

    def test_unclosed_fenced_code_block_in_restored_body_skips_fail_closed(self):
        # N-2: unclosed fence cannot swallow </details> and the end marker.
        for fence in ("```objc\nNSLog(@\"x\");", "~~~\nunclosed"):
            with self.subTest(fence=fence):
                self.add_issue(480, "[Bug] 코드 블록", "로그입니다:\n" + fence)
                self.gemini_handler = lambda _: {
                    "target": "en",
                    "title": "Code block",
                    "body": "Here is the log:\n[[RETRINE_SPAN_0]]",
                }
                log = io.StringIO()
                with redirect_stderr(log):
                    self.assertEqual(mod.process_issue(480), "skipped")
                self.assertIn("unclosed fenced code block", log.getvalue())
                self.assertEqual(self.patches, [])

    def test_stale_write_check_detects_none_to_empty_body_transition(self):
        # HR-10: raw snapshot comparison distinguishes body None vs "".
        self.add_issue(490, "[Bug] 제목만 있음", None)
        get_count = 0

        def flip_none_to_empty(num, issue):
            nonlocal get_count
            get_count += 1
            if get_count == 2:
                issue["body"] = ""

        self.on_issue_get = flip_none_to_empty
        self.gemini_handler = lambda _: {"target": "en", "title": "Title only", "body": ""}
        log = io.StringIO()
        with redirect_stderr(log):
            self.assertEqual(mod.process_issue(490), "stale")
        self.assertIn("changed during translation", log.getvalue())
        self.assertEqual(self.patches, [])


if __name__ == "__main__":
    unittest.main()
