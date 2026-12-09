import json
from pathlib import Path
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[2]
SKILL = ROOT / "skills" / "perfetto-performance-analysis"
CATALOG_PATH = ROOT / "catalog" / "smartperfetto-export.json"
GENERATED = SKILL / "references" / "generated"


class GeneratedReferenceTest(unittest.TestCase):
    def load_catalog(self) -> dict[str, object]:
        return json.loads(CATALOG_PATH.read_text(encoding="utf-8"))

    def test_every_exported_catalog_entry_has_generated_destination(self) -> None:
        catalog = self.load_catalog()
        for collection in ("skills", "strategies", "pipeline_docs"):
            for item in catalog[collection]:
                if item["disposition"] not in {"exported", "merged"}:
                    continue
                path = SKILL / item["destination"]
                self.assertTrue(path.is_file(), item["source_path"])
                prefix = path.read_text(encoding="utf-8")[:800]
                self.assertIn("GENERATED FILE", prefix, item["source_path"])
                self.assertIn(item["source_path"], prefix, item["source_path"])
                self.assertIn(item["source_sha256"], prefix, item["source_path"])

    def test_generated_sql_files_are_nonempty_and_have_provenance(self) -> None:
        sql_files = list((GENERATED / "sql").rglob("*.sql"))
        self.assertGreater(len(sql_files), 100)
        for path in sql_files:
            content = path.read_text(encoding="utf-8")
            self.assertTrue(content.strip(), path)
            self.assertIn("GENERATED FILE", content[:500], path)
            self.assertIn("Source:", content[:500], path)

    def test_generated_text_has_no_trailing_whitespace(self) -> None:
        for path in GENERATED.rglob("*"):
            if not path.is_file():
                continue
            for line_number, line in enumerate(
                path.read_text(encoding="utf-8").splitlines(), start=1
            ):
                self.assertEqual(line, line.rstrip(), f"{path}:{line_number}")

    def test_pipeline_definitions_use_bundled_cards_without_article_distribution(self) -> None:
        catalog = self.load_catalog()
        definitions = [
            item
            for item in catalog["skills"]
            if item["runtime_type"] == "pipeline_definition"
        ]
        self.assertEqual(catalog["pipeline_docs"], [])
        self.assertFalse((GENERATED / "pipelines/docs").exists())
        self.assertTrue(all((SKILL / item["destination"]).is_file() for item in definitions))
        teaching = catalog["pipeline_teaching"]
        text = (SKILL / teaching["destination"]).read_text(encoding="utf-8")
        self.assertIn(teaching["source_path"], text[:800])
        self.assertIn(teaching["source_sha256"], text[:800])
        self.assertEqual(teaching["pipelines"]["CHROME_BROWSER_VIZ"], "S16_CHROMIUM_BROWSER")
        # The source registry maps each pipeline ID to its teaching card. A
        # count alone cannot detect a duplicated ID replacing a missing one.
        definition_cards = {}
        for entry in definitions:
            content = (SKILL / entry["destination"]).read_text(encoding="utf-8")
            metadata = yaml.safe_load(content.split("## Metadata\n\n```yaml\n", 1)[1].split("\n```", 1)[0])
            pipeline_id = metadata["pipeline_id"]
            self.assertNotIn(pipeline_id, definition_cards)
            definition_cards[pipeline_id] = metadata["doc_path"].split("#", 1)[1].upper()
            self.assertIn("../knowledge/rendering-teaching.md#", content)
            self.assertNotIn("skills/pipelines/index.yaml#", content)
        self.assertEqual(definition_cards, teaching["pipelines"])
        for path in GENERATED.rglob("*.sql"):
            self.assertNotIn("skills/pipelines/index.yaml#", path.read_text(encoding="utf-8"), path)

    def test_generated_catalog_records_provenance_and_transformations(self) -> None:
        generated_catalog = json.loads(
            (GENERATED / "catalog.json").read_text(encoding="utf-8")
        )
        source_catalog = self.load_catalog()
        self.assertEqual(
            generated_catalog["source_commit"], source_catalog["source"]["commit"]
        )
        self.assertEqual(generated_catalog["schema_version"], 2)
        self.assertIn("transformations", generated_catalog)

    def test_source_commit_is_recorded_only_in_the_generated_catalog(self) -> None:
        # A per-file commit stamp turns every sync into a whole-tree diff and
        # invalidates every content hash; content hashes carry file identity.
        commit = self.load_catalog()["source"]["commit"]
        holders = sorted(
            path.relative_to(GENERATED).as_posix()
            for path in GENERATED.rglob("*")
            if path.is_file() and commit in path.read_text(encoding="utf-8")
        )
        self.assertEqual(holders, ["catalog.json"])

    def test_strategy_frontmatter_is_preserved_as_portable_metadata(self) -> None:
        startup = (
            GENERATED / "strategies" / "startup.strategy.md"
        ).read_text(encoding="utf-8")
        self.assertIn("## Portable strategy metadata", startup)
        self.assertIn("\nscene: startup\n", startup)

    def test_sql_quick_card_retains_portable_guidance(self) -> None:
        card = (GENERATED / "strategies/knowledge-perfetto-sql.template.md").read_text(
            encoding="utf-8"
        )
        for guidance in (
            "MAX(a,b)/MIN(a,b)",
            "no GREATEST/LEAST",
            "MAX(x)",
            "android_binder_txns",
            "LAG/LEAD",
        ):
            self.assertIn(guidance, card)
        self.assertNotIn("list_stdlib_modules", card)

    def test_strategy_references_remove_product_tool_dependencies(self) -> None:
        strategy_text = "\n".join(
            path.read_text(encoding="utf-8")
            for directory in (GENERATED / "strategies", GENERATED / "knowledge")
            for path in directory.glob("*.md")
        )
        from tools import export_from_smartperfetto as exporter

        # Admitted calls to exported Skills and the preamble notes explaining
        # them are the only permitted product-tool spellings.
        without_admitted = exporter.SKILL_CALL.sub("", strategy_text)
        for equivalent in exporter.PORTABLE_TOOL_EQUIVALENTS.values():
            without_admitted = without_admitted.replace(equivalent.note, "")
        without_admitted = without_admitted.replace(exporter.SKILL_CALL_NOTE, "")
        for token in (
            "submit_plan",
            "invoke_skill",
            "fetch_artifact",
            "create_artifact",
            "navigate_timeline",
            "pin_tracks",
            "execute_sql_on",
            "list_skills",
            "analysis_result_snapshot",
            "get_comparison_context",
            "compare_skill",
            "perfetto_query_by_trace_side",
            "referenceTraceId",
            "tracePairContext",
            "AnalysisResultSnapshot",
            "snapshot_ids",
            "perfetto_skill_run",
            "read_evidence_bundle",
            "portable_checklist",
            "update_plan_phase",
            "lookup_strategy_detail",
            "lookup_knowledge",
            "submit_hypothesis",
            "resolve_hypothesis",
            "flag_uncertainty",
            "write_analysis_note",
            "lookup_sql_schema",
            "process_identity_resolver",
        ):
            self.assertNotIn(token, without_admitted, token)
        self.assertIn(
            "`execute_sql(...)` examples mean to run the contained SQL through "
            "`perfetto_query.py`",
            strategy_text,
        )
        self.assertIn("perfetto_skill.py run", strategy_text)
        self.assertIn("perfetto_compare.py", strategy_text)

    def test_comparison_reference_uses_file_adapter_not_product_snapshots(self) -> None:
        comparison = (
            GENERATED / "skills" / "multi_trace_result_comparison.md"
        ).read_text(encoding="utf-8")
        self.assertIn("perfetto_compare.py", comparison)
        for token in (
            "snapshot_ids",
            "baseline_snapshot_id",
            "analysis_result_snapshot",
            "ComparisonMatrix",
        ):
            self.assertNotIn(token, comparison)

    def test_sql_in_parameters_are_documented_as_json_arrays(self) -> None:
        for name in ("cpu_idle_analysis.md", "pipeline_key_slices_overlay.md"):
            content = (GENERATED / "skills" / name).read_text(encoding="utf-8")
            self.assertIn("type: json_array", content, name)
            self.assertIn("pass a JSON array through --param", content, name)
            self.assertIn("source_type: string", content, name)


if __name__ == "__main__":
    unittest.main()
