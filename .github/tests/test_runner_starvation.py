"""Offline workflow regression checks: python3 -B .github/tests/test_runner_starvation.py (PyYAML)."""
import io
import json
import os
import re
import unittest
from contextlib import redirect_stdout
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest.mock import Mock, mock_open, patch
from urllib.parse import urlsplit

import yaml


def workflow(file):
    path = Path(__file__).resolve().parents[1] / "workflows" / (file + ".yml")
    return yaml.safe_load(path.read_text())


def script(file, job):
    step = workflow(file)["jobs"][job]["steps"][0]["run"]
    namespace = {"__name__": "dry_run"}
    exec(step.split("<<'PY'\n")[1].rsplit("\nPY", 1)[0], namespace)
    return namespace


REPO = "owner/project"
WARNING = "Retrine runner starvation: cancelled queued jobs "
EPOCH = datetime(2026, 1, 1, tzinfo=timezone.utc)


def job(name, number, conclusion=None, **fields):
    return dict({"name": name, "id": number, "steps": [], "runner_id": 0,
                 "check_run_url": f"/checks/{number}", "conclusion": conclusion,
                 "created_at": EPOCH.isoformat(), "status": "completed" if conclusion else "queued"}, **fields)


def mac_job(name, number, conclusion, pool="macos-latest", **fields):
    return job(name, number, conclusion, labels=[pool], **fields)


class Watchdog(unittest.TestCase):
    def watch(self, snapshot, shards="", attempt=1):
        code = script("runner-queue-watchdog", "watch")
        seconds = 0
        log = io.StringIO()
        cancellations = []
        last_read = None
        confirmed_at = None

        def advance(n):
            nonlocal seconds
            self.assertEqual(log.getvalue(), "", "warning emitted before a confirmed cancellation")
            seconds += n

        def post(command, **kwargs):
            self.assertEqual(command, ["gh", "api", "--silent", "-X", "POST",
                                       "repos/owner/project/actions/runs/42/cancel"])
            self.assertEqual(confirmed_at, seconds)
            self.assertTrue(log.getvalue().startswith("::warning::"))
            cancellations.append(seconds)

        def jobs(command):
            nonlocal last_read, confirmed_at
            self.assertEqual(command[-1], f"repos/owner/project/actions/runs/42/attempts/{attempt}/jobs?per_page=100")
            confirmation = seconds == last_read
            if confirmation:
                confirmed_at = seconds
            last_read = seconds
            return json.dumps([{"jobs": snapshot(seconds, confirmation)}])

        code.update(time=Mock(monotonic=lambda: seconds, sleep=advance),
                    datetime=Mock(now=lambda tz: EPOCH + timedelta(seconds=seconds),
                                  fromisoformat=datetime.fromisoformat),
                    subprocess=Mock(check_output=jobs, run=post))
        with patch.dict(os.environ, GITHUB_RUN_ATTEMPT=str(attempt), GITHUB_RUN_ID="42",
                        GITHUB_REPOSITORY=REPO, SHARDS=shards), redirect_stdout(log):
            code["main"]()
        return log.getvalue().splitlines(), cancellations, seconds

    def test_missing_duplicate_active_then_failed_prerequisite(self):
        for name in ("engine", "Plan harnesses", "Repository rules"):
            with self.subTest(name=name):
                shards = "" if name == "engine" else "A"
                other = {"Plan harnesses", "Repository rules"} - {name} if shards else set()

                def snapshot(t, confirm):
                    batch = [job("Harnesses A" if shards else "apple", 1)]
                    batch.extend(job(n, 2, "success") for n in other)
                    if 120 <= t < 150:
                        batch.extend(job(name, n, "success") for n in (3, 4))
                    elif 150 <= t < 180:
                        batch.append(job(name, 3, status="in_progress"))
                    elif t >= 180:
                        batch.append(job(name, 3, "failure"))
                    return batch

                self.assertEqual(self.watch(snapshot, shards), ([], [], 180))

    def test_late_shard_gets_its_own_grace_period(self):
        def snapshot(t, confirm):
            jobs = [job("Plan harnesses", 4, "success"), job("Repository rules", 5, "success"),
                    job("Harnesses 1/2", 1)]
            if t >= 225:
                jobs.append(job("Harnesses 2/2", 2, created_at=(EPOCH + timedelta(seconds=225)).isoformat(),
                                updated_at=(EPOCH + timedelta(seconds=t)).isoformat()))
            return jobs
        warnings, posts, _ = self.watch(snapshot, "1/2,2/2")
        self.assertEqual(warnings, ["::warning::" + WARNING + "1,2"])
        self.assertEqual(posts, [320])

    def test_partial_starvation_after_acquisition_on_confirmation(self):
        def snapshot(t, confirm):
            jobs = [job("Plan harnesses", 1, "success"), job("Repository rules", 2, "success"),
                    job("Harnesses A", 20), job("Harnesses B", 3)]
            if t < 90 or (t == 90 and not confirm):
                jobs.append(job("Harnesses C", 40))
            elif t < 120:
                jobs.append(job("Harnesses C", 40, status="in_progress", runner_id=7))
            else:
                jobs.append(job("Harnesses C", 40, "success", runner_id=7, steps=[{}],
                                completed_at=(EPOCH + timedelta(seconds=120)).isoformat()))
            return jobs
        self.assertEqual(self.watch(snapshot, "A,B,C", attempt=2),
                         (["::warning::" + WARNING + "3,20"], [210], 210))

    def test_terminal_mac_on_confirmation_stops_silently(self):
        for conclusion in ("success", "timed_out", "skipped", "failure"):
            with self.subTest(conclusion=conclusion):
                def snapshot(t, confirm):
                    return [job("apple", 1, conclusion if confirm else None), job("engine", 2, "success")]
                self.assertEqual(self.watch(snapshot), ([], [], 90))

    def test_freed_slot_grace_starts_at_latest_sibling_completion(self):
        def snapshot(t, confirm):
            jobs = [job("Plan harnesses", 1, "success"), job("Repository rules", 2, "success"),
                    job("Harnesses C", 3)]
            for name, number, finish in (("Harnesses A", 4, 100), ("Harnesses B", 5, 120)):
                if t < finish:
                    jobs.append(job(name, number, status="in_progress", runner_id=number))
                else:
                    jobs.append(job(name, number, "success", completed_at=(EPOCH + timedelta(seconds=finish)).isoformat()))
            return jobs
        self.assertEqual(self.watch(snapshot, "A,B,C"), (["::warning::" + WARNING + "3"], [210], 210))

    def test_different_queued_ids_on_confirmation_need_fresh_proof(self):
        def snapshot(t, confirm):
            number = 2 if t > 90 or confirm else 1
            return [job("apple", number), job("engine", 3, "success")]
        self.assertEqual(self.watch(snapshot), (["::warning::" + WARNING + "2"], [100], 100))

    def test_ambiguous_partial_starvation_waits_until_budget_expires(self):
        for sibling in ([job("Harnesses A", 10)], [job("Harnesses B", 2), job("Harnesses B", 3)],
                        [job("Harnesses B", 2, status="waiting")], [job("Harnesses B", 2, runner_id=7)],
                        [job("Harnesses B", 2, steps=[{}])], [job("Harnesses B", 2, "success")],
                        [job("Harnesses B", 2, "success", completed_at="invalid")]):
            with self.subTest(sibling=sibling):
                def snapshot(t, confirm):
                    return [job("Plan harnesses", 4, "success"), job("Repository rules", 5, "success"),
                            job("Harnesses A", 1), *sibling]
                self.assertEqual(self.watch(snapshot, "A,B"), ([], [], 1200))


class Retry(unittest.TestCase):
    def setUp(self):
        self.run = dict(id=42, workflow_id=5, run_number=10, run_attempt=1,
                        actor={"login": "maintainer"},
                        event="pull_request", status="completed", conclusion="cancelled",
                        head_repository={"id": 8, "full_name": REPO, "owner": {"login": "owner"}},
                        head_sha="original", head_branch="feature", pull_requests=[{"number": 7}],
                        created_at=EPOCH.isoformat())
        self.pr = dict(number=7, state="open", user={"login": "contributor"},
                       head={"repo": {"id": 8}, "ref": "feature", "sha": "original"},
                       created_at=EPOCH.isoformat())
        self.runs = [self.run]
        self.jobs = [mac_job("apple", 1, "cancelled"), job("engine", 2, "success", steps=[{}]),
                     job("Runner watchdog / Watch queue", 3, "success", steps=[{}])]
        self.annotations = {3: [dict(annotation_level="warning", message=WARNING + "1")]}

    def reruns(self, *, first=None, second=None):
        code = script("runner-starvation-retry", "retry")
        reads = iter([self.run if snapshot is None else snapshot for snapshot in (first, second)])

        def response(endpoint):
            path = urlsplit(endpoint).path
            if path.endswith("/actions/runs/42"):
                return next(reads)
            if path.endswith("/jobs"):
                self.assertEqual(path, f"repos/{REPO}/actions/runs/42/attempts/{self.run['run_attempt']}/jobs")
                return {"jobs": self.jobs}
            if path.endswith("/annotations"):
                return self.annotations.get(int(path.split("/")[-2]), [])
            if path.endswith("/pulls/7"):
                return self.pr
            if path.endswith("/pulls"):
                return [self.pr]
            if path.endswith("/workflows/5/runs"):
                return {"total_count": len(self.runs), "workflow_runs": self.runs}
            self.fail(endpoint)

        rerun = Mock()
        code.update(api=response, pages=lambda endpoint: [response(endpoint)], subprocess=Mock(run=rerun))
        with patch.dict(os.environ, GITHUB_EVENT_PATH="event.json", GH_REPO=REPO), \
                patch("builtins.open", mock_open(read_data=json.dumps({"workflow_run": self.run}))), \
                redirect_stdout(io.StringIO()):
            code["main"]()
        return [call.args[0] for call in rerun.call_args_list]

    def test_successful_engine_and_both_watchdog_conclusions(self):
        for conclusion in ("success", "cancelled"):
            with self.subTest(conclusion=conclusion):
                self.jobs[-1]["conclusion"] = conclusion
                self.assertEqual(self.reruns(), [["gh", "run", "rerun", "42"]])

    def test_marker_never_excuses_failed_engine_or_started_mac(self):
        self.jobs[1]["conclusion"] = "failure"
        self.assertEqual(self.reruns(), [])
        self.jobs[1]["conclusion"] = "success"
        self.jobs[0]["steps"] = [{}]
        self.assertEqual(self.reruns(), [])

    def test_partial_receipt_requires_exact_ids_of_untouched_cancelled_shards(self):
        self.run["run_attempt"] = 2
        self.jobs = [job("Plan harnesses", 1, "success"), job("Repository rules", 2, "success"),
                     mac_job("Harnesses A", 20, "cancelled", "macos-26-intel"),
                     mac_job("Harnesses B", 3, "cancelled", "macos-26-intel"),
                     mac_job("Harnesses C", 40, "success", "macos-26-intel", steps=[{}]),
                     job("Runner watchdog / Watch queue", 4, "cancelled")]
        for ids, expected in (("3,20", [["gh", "run", "rerun", "42"]]), ("3", []),
                              ("3,20,40", []), ("20,3", [])):
            with self.subTest(ids=ids):
                self.annotations = {4: [dict(annotation_level="warning", message=WARNING + ids)]}
                self.assertEqual(self.reruns(), expected)
        self.annotations[4][0]["message"] = WARNING + "3,20"
        for changed in ({"status": "in_progress"}, {"runner_id": 17}, {"conclusion": "skipped"}):
            with self.subTest(changed=changed), patch.dict(self.jobs[2], changed):
                self.assertEqual(self.reruns(), [])
        with patch.dict(self.jobs[4], labels=["ubuntu-latest"]):
            self.assertEqual(self.reruns(), [])

    def test_only_same_repo_watchdog_can_issue_receipt(self):
        with patch.dict(self.run["head_repository"], full_name="fork/project"):
            self.assertEqual(self.reruns(), [])
        self.annotations[1] = self.annotations.pop(3)
        self.assertEqual(self.reruns(), [])

    def natural(self):
        self.jobs = [mac_job("Harnesses 1/1", 1, "failure")]
        self.annotations = {1: [{"message": "Job was not acquired by Runner"}]}

    def test_receipt_requires_known_non_dependabot_actor_and_author(self):
        for obj, key in ((self.run, "actor"), (self.pr, "user")):
            for identity in ({"login": "dependabot[bot]"}, None, {}):
                with self.subTest(key=key, identity=identity), patch.dict(obj, {key: identity}):
                    self.assertEqual(self.reruns(), [])

    def test_dependabot_can_retry_natural_mac_starvation(self):
        self.natural()
        self.run["actor"] = self.pr["user"] = {"login": "dependabot[bot]"}
        self.assertEqual(self.reruns(), [["gh", "run", "rerun", "42"]])

    def test_neither_proof_accepts_a_job_requesting_the_wrong_pool(self):
        for proof in ("receipt", "natural"):
            if proof == "natural":
                self.natural()
            for attempt, wrong_pool in ((1, "macos-26-intel"), (2, "macos-latest")):
                self.run["run_attempt"] = attempt
                for labels in (["ubuntu-latest"], [wrong_pool], None):
                    with self.subTest(proof=proof, attempt=attempt, labels=labels):
                        self.jobs[0]["labels"] = labels
                        self.assertEqual(self.reruns(), [])

    def test_acquisition_failure_with_cancelled_running_sibling(self):
        self.run["conclusion"] = "failure"
        self.jobs = [mac_job("Harnesses 1/5", 1, "success", steps=[{}]),
                     mac_job("Harnesses 2/5", 2, "success", steps=[{}]),
                     mac_job("Harnesses 3/5", 3, "cancelled", runner_id=31, steps=[{}]),
                     mac_job("Harnesses 4/5", 4, "failure"), mac_job("Harnesses 5/5", 5, "failure"),
                     job("Runner watchdog / Watch queue", 6, "success", steps=[{}])]
        missed = {"message": "The job was not acquired by Runner of type hosted even after multiple attempts"}
        self.annotations = {3: [{"message": "The operation was canceled."}], 4: [missed], 5: [missed]}
        self.assertEqual(self.reruns(), [["gh", "run", "rerun", "42"]])

    def test_linux_acquisition_failure_without_mac_proof(self):
        self.jobs[1] = job("engine", 2, "failure")
        self.annotations = {2: [{"message": "Job was not acquired by Runner"}]}
        self.assertEqual(self.reruns(), [])

    def test_unacquired_job_cannot_excuse_failure_timeout_or_skipped_workload(self):
        self.natural()
        self.run["conclusion"] = "failure"
        for conclusion, steps in (("failure", [{}]), ("timed_out", []), ("skipped", [])):
            with self.subTest(conclusion=conclusion):
                self.jobs[1:] = [mac_job("Harnesses B", 2, conclusion, steps=steps)]
                self.annotations[2] = self.annotations[1]
                self.assertEqual(self.reruns(), [])

    def test_cancelled_jobs_alone_are_not_starvation(self):
        self.jobs = [mac_job("Harnesses 1/2", 1, "cancelled"), mac_job("Harnesses 2/2", 2, "cancelled")]
        self.annotations = {}
        self.assertEqual(self.reruns(), [])

    def test_head_moved_before_new_workflow_started(self):
        self.natural()
        self.pr["head"]["sha"] = "new"
        self.assertEqual(self.reruns(), [])

    def test_newer_workflow_on_same_branch_even_at_same_sha(self):
        self.natural()
        self.runs.append(dict(self.run, id=44, run_number=11))
        self.assertEqual(self.reruns(), [])

    def test_event_already_stale_on_first_read(self):
        for change in ({"run_attempt": 2}, {"status": "in_progress"}):
            with self.subTest(change=change):
                self.assertEqual(self.reruns(first=dict(self.run, **change)), [])

    def test_manual_rerun_during_inspection(self):
        for change in ({"run_attempt": 2}, {"status": "in_progress"}):
            with self.subTest(change=change):
                self.assertEqual(self.reruns(second=dict(self.run, **change)), [])

    def test_fork_with_no_pr_association_and_attempt_limit(self):
        self.natural()
        self.run.update(head_repository={"id": 12, "full_name": "fork/project", "owner": {"login": "fork"}},
                        pull_requests=[])
        self.pr["head"]["repo"]["id"] = 12
        self.jobs.append(job("Runner watchdog", 2, "skipped"))
        for attempt, pool in ((1, "macos-latest"), (2, "macos-26-intel")):
            self.run["run_attempt"] = attempt
            self.jobs[0]["labels"] = [pool]
            self.assertEqual(self.reruns(), [["gh", "run", "rerun", "42"]])
        self.run["run_attempt"] = 3
        self.jobs[0]["labels"] = ["macos-latest"]
        self.assertEqual(self.reruns(), [])


class WorkflowPolicy(unittest.TestCase):
    def test_watchdog_trust_cancellation_and_attempt_gates(self):
        for file, name in (("harness", "runner-watchdog"), ("wireguard-check", "runner-watchdog"),
                           ("runner-queue-watchdog", "watch")):
            with self.subTest(file=file):
                job = workflow(file)["jobs"][name]
                gates = [term.strip() for term in job["if"].split("&&")]
                self.assertNotIn("||", job["if"])
                for guard in ("github.event_name == 'pull_request'",
                              "github.event.pull_request.head.repo.full_name == github.repository",
                              "github.actor != 'dependabot[bot]'",
                              "github.event.pull_request.user.login != 'dependabot[bot]'"):
                    self.assertIn(guard, gates)
                if name == "runner-watchdog":
                    self.assertIn("fromJSON(github.run_attempt) < 3", gates)
                for item in [job, *job.get("steps", [])]:
                    self.assertNotIn("always()", item.get("if", ""))
        self.assertIn("github.event.workflow_run.run_attempt < 3",
                      [s.strip() for s in workflow("runner-starvation-retry")["jobs"]["retry"]["if"].split("&&")])

    def test_retry_pool_and_concurrency_isolation(self):
        for file, name in (("harness", "harness"), ("wireguard-check", "apple")):
            with self.subTest(file=file):
                config = workflow(file)
                pool = config["jobs"][name]["runs-on"]
                intel_digits = re.findall(r"endsWith\(github.run_attempt, '(\d)'\)", pool)
                self.assertEqual([n in intel_digits for n in "123"], [False, True, False])
                self.assertIn("&& 'macos-26-intel' || 'macos-latest'", pool)
                first = "github.run_attempt == '1'"
                if file == "wireguard-check":
                    first = "github.event_name == 'pull_request' && " + first
                    self.assertEqual(config["concurrency"]["cancel-in-progress"], "${{ " + first + " }}")
                else:
                    self.assertIs(config["concurrency"]["cancel-in-progress"], True)
                group = config["concurrency"]["group"]
                self.assertIn("${{ github.ref }}", group)
                self.assertTrue(group.endswith("${{ " + first + " && 'latest' || github.run_id }}"))

    def test_queue_suite_runs_even_without_mac_shards(self):
        config = workflow("harness")
        # safe_load reads the unquoted Actions "on" key as YAML 1.1 true.
        self.assertTrue({"push", "pull_request"} <= config[True].keys())
        plan = config["jobs"]["plan"]
        self.assertNotIn("if", plan)
        [step] = [s for s in plan["steps"] if ".github/tests/test_runner_starvation.py" in s.get("run", "")]
        self.assertNotIn("if", step)


if __name__ == "__main__":
    unittest.main()
