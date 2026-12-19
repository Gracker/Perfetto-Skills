import json
from pathlib import Path
import sys
import tempfile
import unittest

from tests.support import (
    SCRIPTS,
    fixture_available,
    fixture_path,
    run_command,
    run_commands_concurrently,
    trace_processor,
)


RUNNER_FIXTURES = (
    "startup-light-api36",
    "scroll-aosp-api35",
    "flutter-texture-api35",
    "callstack-sampling",
    "scroll-oppo-api36",
)


def required_execution_errors(result: dict[str, object]) -> list[str]:
    errors: list[str] = []

    def visit(run: dict[str, object], path: str = "", optional_branch: bool = False) -> None:
        for step in run.get("steps", []):
            label = f"{path}/{step['step_id']}"
            step_optional = optional_branch or bool(step.get("optional"))
            if not step_optional and step["status"] in {"error", "unsupported"}:
                errors.append(f"{label}: {step.get('error', step['status'])}")
            if isinstance(step.get("child"), dict):
                visit(step["child"], label, step_optional)
            for item in step.get("items", []):
                visit(item["result"], label, step_optional)

    visit(result)
    return errors


@unittest.skipUnless(
    all(fixture_available(fixture_id) for fixture_id in RUNNER_FIXTURES),
    "full PERFETTO_FIXTURE_ROOT not configured",
)
class SkillRunnerIntegrationTest(unittest.TestCase):
    def test_representative_complete_skill_graphs_run_without_hidden_step_errors(self) -> None:
        cases = [
            ("startup_analysis", "startup-light-api36", []),
            ("scrolling_analysis", "scroll-aosp-api35", []),
            ("anr_analysis", "startup-light-api36", []),
            ("memory_analysis", "startup-light-api36", []),
            (
                "rendering_pipeline_detection",
                "flutter-texture-api35",
                ["--param", 'package="com.example.friendscircle.v27.textureview"'],
            ),
            (
                "callstack_analysis",
                "callstack-sampling",
                [],
            ),
            (
                "jank_frame_detail",
                "scroll-oppo-api36",
                [
                    "--param", "start_ts=506731768732822",
                    "--param", "end_ts=506731787394072",
                    "--param", "frame_ts=506731768732822",
                    "--param", "frame_dur=18661250",
                    "--param", "dur_ms=18.66125",
                    "--param", "frame_id=59665037",
                    "--param", 'package="com.example.wechatfriendforcustomscroller"',
                    "--param", 'jank_type="App Deadline Missed"',
                ],
            ),
        ]
        with tempfile.TemporaryDirectory() as temporary:
            outputs = [Path(temporary) / skill_id for skill_id, _filename, _extra in cases]
            completions = run_commands_concurrently(
                [
                    [
                        sys.executable,
                        str(SCRIPTS / "perfetto_skill.py"),
                        "run",
                        str(fixture_path(filename)),
                        "--skill",
                        skill_id,
                        "--trace-processor",
                        trace_processor(),
                        "--output-dir",
                        str(output),
                        *extra,
                    ]
                    for (skill_id, filename, extra), output in zip(cases, outputs)
                ]
            )
            for (skill_id, _filename, _extra), output, completed in zip(cases, outputs, completions):
                with self.subTest(skill=skill_id):
                    self.assertEqual(completed.returncode, 0, completed.stderr)
                    result = json.loads((output / "result.json").read_text(encoding="utf-8"))
                    self.assertTrue(result["success"], result)
                    self.assertEqual(result["processor"]["status"], "verified")
                    self.assertEqual(required_execution_errors(result), [])
                    self.assertGreater(len(result["evidence"]), 0)
                    self.assertTrue(
                        all(item.get("processor", {}).get("status") == "verified" for item in result["evidence"]),
                        result["evidence"],
                    )


@unittest.skipUnless(
    fixture_available("scroll-oppo-api36"),
    "scroll-oppo-api36 fixture not configured",
)
class ScrollingFrequencyRegressionTest(unittest.TestCase):
    def test_frequency_queries_return_evidence_on_recorded_cpu_frequency_trace(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            completed = run_command(
                [
                    sys.executable,
                    str(SCRIPTS / "perfetto_skill.py"),
                    "run",
                    str(fixture_path("scroll-oppo-api36")),
                    "--skill",
                    "scrolling_analysis",
                    "--param",
                    'package="com.example.wechatfriendforcustomscroller"',
                    "--trace-processor",
                    trace_processor(),
                    "--output-dir",
                    temporary,
                ]
            )
            self.assertEqual(completed.returncode, 0, completed.stderr)
            result = json.loads((Path(temporary) / "result.json").read_text(encoding="utf-8"))
        self.assertTrue(result["success"])
        steps = {step["step_id"]: step for step in result["steps"]}
        expected_rows = {
            "session_stats_batch": 2,
            "batch_frame_root_cause": 7,
            "global_context_flags": 1,
            "session_cpu_freq": 1,
        }
        for step_id, count in expected_rows.items():
            with self.subTest(step=step_id):
                step = steps[step_id]
                self.assertEqual(step["status"], "observed", step.get("error"))
                self.assertEqual(len(step["rows"]), count)
                if step_id == "session_cpu_freq":
                    self.assertGreater(step["rows"][0]["frequency_covered_ns"], 0)
                    self.assertGreater(step["rows"][0]["max_freq_mhz"], 0)


if __name__ == "__main__":
    unittest.main()
