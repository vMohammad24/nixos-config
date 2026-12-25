import importlib.util
import json
import runpy
import sqlite3
import subprocess as sp
import sys
import tempfile
import unittest
from contextlib import closing
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("deployment", sys.argv[1])
deploy = importlib.util.module_from_spec(spec)
spec.loader.exec_module(deploy)
helpers = runpy.run_path(sys.argv[2])
deploy.integrity = helpers["integrity"]
deploy.prepare = helpers["prepare"]


class Deployment(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        for name in ("ROOT", "STATE", "UNIT_DIR", "GC", "METRICS", "CURRENT", "PROFILE", "PENDING"):
            setattr(deploy, name, root / name)
        deploy.GC.mkdir()
        self.old, self.new = root / "previous", root / "updated"
        for system, version in [(self.old, "1.38"), (self.new, "1.40")]:
            units = system / "etc/systemd/system"
            units.mkdir(parents=True)
            (units / "qui.service").write_text(f"ExecStart=/nix/store/fake-qui-{version}/bin/qui serve\n")
            (units / "other.service").write_text("ExecStart=/nix/store/unchanged/bin/other\n")
        deploy.CURRENT.symlink_to(self.new)
        deploy.PROFILE.symlink_to(self.old)
        self.db = root / "qui.db"
        self.config = {"services": {"qui": [str(root)], "other": []}, "postgres": {}, "health": "health"}
        self.write("CREATE TABLE torrents(id INTEGER)")
        self.manifest = {"sqlite": {str(self.db): {"unit": "qui", "schema": deploy.schema(self.db)}},
                         "postgres": {}, "previous": str(self.old)}
        self.token = "0" * 36
        deploy.PENDING.write_text(self.token)
        deploy.atomic(deploy.ROOT / self.token / "manifest.json", json.dumps(self.manifest))
        self.dropin = deploy.UNIT_DIR / "qui.service.d/95-server-deploy.conf"

    def write(self, statement):
        with closing(sqlite3.connect(self.db)) as db:
            db.execute(statement)
            db.commit()

    def run_rollback(self, log="", result=0, health=0):
        def run(cmd, **kwargs):
            code = 0
            if str(cmd[0]).endswith("/switch-to-configuration"):
                deploy.CURRENT.unlink()
                deploy.CURRENT.symlink_to(self.old)
                code = result
            if cmd[0] == "health":
                code = health
            return sp.CompletedProcess(cmd, code)
        with patch.object(deploy.sp, "run", side_effect=run), patch.object(deploy.time, "sleep"), \
                patch.object(deploy.sp, "check_output", return_value=log):
            deploy.main(self.config, "rollback", [str(self.old)])

    def test_migration_retains_new_binary_and_writes(self):
        self.write("ALTER TABLE torrents ADD name TEXT")
        self.write("INSERT INTO torrents VALUES (1,'new write')")
        before = self.db.read_bytes()
        self.run_rollback()
        self.assertIn("1.40", self.dropin.read_text())
        self.assertEqual(self.db.read_bytes(), before)
        self.assertEqual((deploy.GC / "server-deploy-qui").resolve(), self.new)
        deploy.apply_retained(self.new, self.config)
        self.assertFalse(self.dropin.exists())
        deploy.apply_retained(self.old, self.config)
        self.assertTrue(self.dropin.exists())
        self.assertFalse((deploy.STATE / "other.json").exists())

    def test_data_only_change(self):
        self.write("INSERT INTO torrents VALUES (1)")
        self.run_rollback()
        self.assertFalse(self.dropin.exists())

    def test_explicit_incompatible_downgrade(self):
        self.run_rollback("failed to run migrations: qui v1.38.0 does not know its migrations", result=4)
        self.assertIn("1.40", self.dropin.read_text())

    def test_rollback_failure(self):
        for result, health in [(1, 0), (4, 1)]:
            with self.assertRaises(RuntimeError):
                self.run_rollback(result=result, health=health)
            self.assertTrue((deploy.METRICS / "deployment-rollback_failed-server.prom").exists())
            self.assertTrue(deploy.PENDING.exists())

    def test_missing_database(self):
        self.db.unlink()
        with self.assertRaises(sqlite3.Error):
            deploy.migrated(self.manifest, self.config, {"qui"}, verify=True)
        self.assertFalse(self.db.exists())

    def test_postgres_change(self):
        self.config["postgres"]["status"] = ["podman-status"]
        self.manifest["postgres"]["status"] = "old"
        with patch.object(deploy, "pg_schema", return_value="new"):
            self.assertEqual(deploy.migrated(self.manifest, self.config, {"podman-status"}), {"podman-status"})

    def test_historical_copy_cannot_replace_primary(self):
        copies = self.db.parent / "copies"
        copies.mkdir()
        self.db.rename(copies / "qui-v1.38.0.db")
        with self.assertRaisesRegex(ValueError, "Missing primary"):
            deploy.inventory({"services": {"qui": ["/"]}, "required": {"qui": "qui.db"}}, copies)

    def test_unstable_rollback(self):
        with patch.object(deploy.sp, "run", side_effect=[
                sp.CompletedProcess([], 0), sp.CompletedProcess([], 0),
                *[sp.CompletedProcess([], 0, stdout=str(i)) for i in range(8)]]), patch.object(deploy.time, "sleep"):
            deploy.CURRENT.unlink()
            deploy.CURRENT.symlink_to(self.old)
            with self.assertRaisesRegex(RuntimeError, "did not recover"):
                deploy.main(self.config, "rollback", [str(self.old)])

    def test_snapshot_failure(self):
        with patch.object(deploy, "snapshot", side_effect=ValueError), self.assertRaises(ValueError):
            deploy.main(self.config, "snapshot", [self.token])
        self.assertTrue((deploy.METRICS / "deployment-failed-server.prom").exists())


unittest.main(argv=sys.argv[:1])
