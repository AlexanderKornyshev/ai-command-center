import json
import unittest
from unittest.mock import patch

import local
import opencode_jobs as oc


class ModelCatalogTests(unittest.TestCase):
    def test_selected_new_models_reach_the_cli(self):
        codex = {"models": [{"visibility": "list", "slug": "future-codex", "display_name": "Future"},
                            {"visibility": "hide", "slug": "hidden", "display_name": "Hidden"}]}
        reply = {"type": "control_response", "response": {"subtype": "success", "request_id": "acc-models",
                 "response": {"models": [{"value": "opus", "resolvedModel": "claude-future",
                                           "displayName": "Future Claude", "supportedEffortLevels": ["low"]}]}}}
        with patch.object(local, "_cli_codex", local._codex_catalog(codex)), \
             patch.object(local, "_cli_claude", local._claude_catalog(json.dumps(reply))):
            for engine, field, model in (("Codex", "codexModel", "future-codex"),
                                         (local.CLAUDE, "model", "claude-future"),
                                         (local.CLAUDE, "model", "opus")):
                args = local.command(engine, [], None, ".", {field: model})
                self.assertIn(model, args)
            for engine, field, model in (("Codex", "codexModel", "hidden"), (local.CLAUDE, "model", "unknown")):
                with self.assertRaises(ValueError):
                    local.command(engine, [], None, ".", {field: model})
            self.assertNotIn("--effort", local.command(local.CLAUDE, [], None, ".",
                             {"model": "claude-future", "claudeEffort": "max"}))

    def test_refresh_failure_keeps_catalog_and_throttles_retries(self):
        with patch.object(local, "_cli_codex", {"selected": {}}), patch.object(local, "_cli_claude", {"saved": {}}), \
             patch.object(local, "_last_cli_refresh", None), patch.object(local.subprocess, "run", side_effect=OSError) as cli:
            local.refresh_cli_models()
            local.refresh_cli_models()
            self.assertEqual(cli.call_count, 2)
            self.assertEqual(list(local.codex_models()), ["selected"])
            self.assertEqual(list(local.claude_models()), ["saved"])

    def test_explicit_reviewer_survives_preview_and_is_checked_in_receipt(self):
        catalog = oc.model_catalog({"opencode_catalog":{"engineers":["gpt-future"],"reviewers":["claude-future"]}})
        with patch.object(oc, "projects", return_value=["dev-mcp"]):
            body = oc.envelope("dev-mcp", "task", "ubuntu", True, "gpt-future", {},
                               selected="claude-future", catalog=catalog)
            with self.assertRaises(ValueError):
                oc.envelope("dev-mcp", "task", "ubuntu", True, "gpt-future", {},
                            selected="claude-future", catalog=oc.model_catalog({}))
        receipt = dict(body, state="waiting_confirmation", job_id="a"*32)
        self.assertEqual(oc.verify(receipt,body)["parameters"]["opencode_reviewer"], "claude-future")
        for changed in ("", "claude-other"):
            with self.assertRaises(ValueError):
                oc.verify(dict(receipt, parameters=dict(body["parameters"],opencode_reviewer=changed)),body)
