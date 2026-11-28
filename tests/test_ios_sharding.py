import importlib.util
from pathlib import Path
import unittest


spec = importlib.util.spec_from_file_location(
    "plan_ui_shard", Path(__file__).resolve().parents[1] / "scripts/ios/plan-ui-shard.py"
)
planner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(planner)


def inventory(identifiers):
    return {
        "errors": [],
        "values": [{"enabledTests": [{"identifier": name} for name in identifiers]}],
    }


class ShardingTests(unittest.TestCase):
    def test_new_tests_run_once_and_input_order_does_not_change_shards(self):
        identifiers = [f"UITests/StartupTests/test{i}" for i in range(12)]
        identifiers.append("UITests/NewSuite/testNewCase")
        shards, totals = planner.plan(inventory(identifiers), 5)
        self.assertCountEqual([name for shard in shards for name in shard], identifiers)
        self.assertEqual(planner.plan(inventory(reversed(identifiers)), 5), (shards, totals))

    def test_incomplete_inventory_cannot_authorize_an_ipa(self):
        with self.assertRaises(ValueError):
            planner.plan({"errors": ["Xcode enumeration failed"], "values": []}, 5)
        with self.assertRaises(ValueError):
            planner.plan(inventory(["UITests/NewSuite/testOnlyCase"]), 5)
