import hashlib
import json
import os
import re
import runpy
import shutil
import sqlite3
import subprocess as sp
import sys
import tempfile
import time
from contextlib import closing
from pathlib import Path

ROOT = Path("/mnt/HDD/backups/deployments")
CURRENT = Path("/run/current-system")
PROFILE = Path("/nix/var/nix/profiles/system")
STATE = Path("/var/lib/server-deploy")
METRICS = Path("/var/lib/prometheus-node-exporter-text-files")
PENDING = Path("/run/server-deploy.pending")
UNIT_DIR = Path("/run/systemd/system")
GC = Path("/nix/var/nix/gcroots")
MIGRATION = re.compile(r"does not know its migrations|database (?:schema |version )?(?:is )?(?:newer|too new)|"
                       r"unsupported (?:database|schema) version|cannot downgrade|unknown migration|"
                       r"migration.*(?:not found|incompatible|missing locally)", re.I)


def atomic(path, data, mode=0o600):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False, mode="w") as f:
        f.write(data)
        os.fchmod(f.fileno(), mode)
    os.replace(f.name, path)


def event(kind, generation, unit="server"):
    print(f"Deployment {generation.name[:10]} {kind} {unit}", file=sys.stderr, flush=True)
    labels = f'event="{kind}",generation="{generation.name[:10]}",unit="{unit}"'
    atomic(METRICS / f"deployment-{kind}-{unit}.prom",
           f'server_deployment_event_seconds{{{labels}}} {int(time.time())}\n', 0o644)


def schema(path, verify=False):
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True, timeout=10)) as db:
        if verify and integrity(db) is False:
            raise ValueError(f"Damaged SQLite database: {path}")
        definition = db.execute("SELECT type,name,sql FROM sqlite_schema ORDER BY type,name").fetchall()
        version = db.execute("PRAGMA user_version").fetchone()
        return hashlib.sha256(repr((definition, version)).encode()).hexdigest()


def pg_schema(database):
    output = sp.check_output(["runuser", "-u", "postgres", "--", "pg_dump", "--schema-only",
                              "--no-owner", "--no-privileges", database], timeout=60)
    return hashlib.sha256(b"\n".join(line for line in output.splitlines()
                                    if not line.startswith((b"--", b"\\")))).hexdigest()


def commands(system, units):
    result = {}
    for unit in units:
        file = system / "etc/systemd/system" / (unit + ".service")
        if not file.exists():
            continue
        lines = file.read_text().splitlines()
        starts = [line for line in lines if line.startswith("ExecStart=")]
        if len(starts) == 1 and re.match(r'ExecStart="?/nix/store/', starts[0]):
            result[unit] = starts[0]
    return result


def inventory(config, copies):
    result = {}
    for unit, roots in config["services"].items():
        names = set()
        for root in roots:
            base = copies / root.lstrip("/")
            for copy in base.rglob("*"):
                if copy.is_file() and copy.suffix.lower() in (".db", ".sqlite3", ".sqlite"):
                    names.add(copy.name.lower())
                    source = Path("/") / copy.relative_to(copies)
                    result[str(source)] = {"unit": unit, "schema": schema(copy)}
        primary = config["required"].get(unit)
        if primary and primary not in names:
            raise ValueError(f"Missing primary SQLite database {unit}/{primary}")
        if unit in config["required"] and not names:
            raise ValueError(f"No SQLite snapshot for {unit}")
    return result


def snapshot(config, token, previous):
    if not re.fullmatch(r"[0-9a-f-]{36}", token):
        raise ValueError("Invalid deployment id")
    if not os.path.ismount("/mnt/HDD"):
        raise RuntimeError("HDD not mounted")
    ROOT.mkdir(mode=0o700, exist_ok=True)
    if ROOT.is_symlink() or ROOT.stat().st_uid or ROOT.stat().st_mode & 0o077:
        raise RuntimeError("Unsafe deployment snapshot directory")
    with tempfile.TemporaryDirectory(dir=ROOT) as tmp:
        stage = Path(tmp)
        sp.run(["systemctl", "start", "backup-vaultwarden.service"], check=True, timeout=120)
        shutil.copytree(config["vaultBackup"], stage / "vaultwarden", symlinks=True)
        vault = stage / "vaultwarden/db.sqlite3"
        if vault.is_symlink():
            raise ValueError("Unsafe Vaultwarden snapshot")
        schema(vault, verify=True)
        roots = {Path(root) for paths in config["services"].values() for root in paths}
        if prepare(stage / "sqlite", sorted(roots)):
            raise RuntimeError("Damaged SQLite snapshot")
        databases = inventory(config, stage / "sqlite")
        with (stage / "postgres.sql").open("xb") as dump:
            sp.run(["runuser", "-u", "postgres", "--", "pg_dumpall"], stdout=dump, check=True, timeout=300)
        with (stage / "postgres.sql").open("rb") as dump:
            sp.run([config["verifyPG"], *config["postgres"]], stdin=dump, check=True, timeout=600,
                   stdout=sys.stderr)
        pg = {name: pg_schema(name) for name in config["postgres"]}
        packages = {key: line.split("/nix/store/")[1].split("/")[0].strip('"')
                    for key, line in commands(previous, config["services"]).items()}
        manifest = dict(previous=str(previous), packages=packages, sqlite=databases, postgres=pg,
                        created=int(time.time()), token=token)
        atomic(stage / "manifest.json", json.dumps(manifest, indent=2))
        os.rename(stage, ROOT / token)
    completed = sorted((p for p in ROOT.iterdir() if re.fullmatch(r"[0-9a-f-]{36}", p.name)
                        and (p / "manifest.json").is_file()), key=lambda p: p.stat().st_mtime, reverse=True)
    for old in completed[5:]:
        shutil.rmtree(old)
    print(f"Verified {len(databases)} SQLite copies and {len(pg)} PostgreSQL databases", file=sys.stderr)


def migrated(manifest, config, changed, verify=False):
    affected = set()
    for name, row in manifest["sqlite"].items():
        unit = row["unit"]
        if unit not in changed:
            continue
        try:
            if schema(Path(name), verify) != row["schema"]:
                affected.add(unit)
        except (OSError, sqlite3.Error, ValueError):
            if verify:
                raise
            affected.add(unit)
    for database, digest in manifest["postgres"].items():
        apps = set(config["postgres"][database]) & changed
        if apps:
            try:
                if pg_schema(database) != digest:
                    affected.update(apps)
            except sp.SubprocessError:
                if verify:
                    raise
                affected.update(apps)
    return affected


def apply_retained(system, config):
    for unit in config["services"]:
        record = STATE / (unit + ".json")
        dropin = UNIT_DIR / (unit + ".service.d/95-server-deploy.conf")
        if record.exists():
            data = json.loads(record.read_text())
            if data["previous"] == str(system):
                atomic(dropin, "[Service]\nExecStart=\n" + data["command"] + "\n", 0o644)
                continue
        dropin.unlink(missing_ok=True)


def retain(previous, target, unit, command):
    link = GC / ("server-deploy-" + unit)
    temp = link.with_suffix(".new")
    temp.unlink(missing_ok=True)
    temp.symlink_to(target)
    os.replace(temp, link)
    atomic(STATE / (unit + ".json"), json.dumps(dict(previous=str(previous), command=command)))
    event("migration", target, unit)


def read_manifest(token):
    if not re.fullmatch(r"[0-9a-f-]{36}", token):
        raise ValueError("Invalid deployment id")
    return json.loads((ROOT / token / "manifest.json").read_text())


def changed_apps(previous, target, config):
    old = commands(previous, config["services"])
    new = commands(target, config["services"])
    return {u: cmd for u, cmd in new.items() if u in old and old[u] != cmd}


def rollback(previous, config, token):
    target = CURRENT.resolve()
    event("rollback", target)
    since = int(time.time())
    changes = changed_apps(previous, target, config)
    protected = set()
    if changes:
        try:
            protected = migrated(read_manifest(token), config, changes.keys())
        except (ValueError, OSError):
            protected = set(changes)
        for unit in protected:
            retain(previous, target, unit, changes[unit])
    apply_retained(previous, config)
    sp.run(["nix-env", "--profile", PROFILE, "--set", previous], check=True)
    activation = sp.run([previous / "bin/switch-to-configuration", "switch"])
    if activation.returncode not in (0, 4) or CURRENT.resolve() != previous:
        raise RuntimeError("Rollback activation failed")
    healthy = 0
    last_sample = None
    for attempt in range(8):
        for unit in changes.keys() - protected:
            log = sp.check_output(["journalctl", "--since", f"@{since}", "--no-pager",
                                   "-o", "cat", "-u", unit + ".service", "-n", "100"], text=True)
            if MIGRATION.search(log):
                retain(previous, target, unit, changes[unit])
                protected.add(unit)
                apply_retained(previous, config)
                sp.run(["systemctl", "daemon-reload"], check=True)
                sp.run(["systemctl", "restart", unit + ".service"], check=False)
        sample = sp.run([config["health"]], stdout=sp.PIPE)
        if PROFILE.resolve() == previous and sample.returncode == 0:
            healthy = healthy + 1 if sample.stdout == last_sample else 1
            last_sample = sample.stdout
            if healthy == 3:
                return
        else:
            healthy = 0
        time.sleep(10)
    raise RuntimeError("Rollback did not recover all services")


def main(config, action, args):
    current = CURRENT.resolve()
    if action == "activate":
        apply_retained(Path(args[0]), config)
        return
    if action == "failure":
        event("failed", current)
        return
    if action == "snapshot":
        token = args[0]
        try:
            snapshot(config, token, current)
        except Exception:
            event("failed", current)
            raise
        event("started", current)
        return
    token = PENDING.read_text().strip()
    if action == "rollback":
        try:
            rollback(Path(args[0]), config, token)
        except Exception:
            event("rollback_failed", current)
            raise
        event("recovered", CURRENT.resolve())
    elif action == "verify":
        manifest = read_manifest(token)
        if current != PROFILE.resolve():
            raise RuntimeError("Running and persistent generations differ")
        changes = changed_apps(Path(manifest["previous"]), current, config)
        migrated(manifest, config, set(config["services"]), verify=True)
        print(f"Verified deployment snapshot and {len(changes)} changed application commands", file=sys.stderr)
    elif action == "complete":
        for unit in config["services"]:
            record = STATE / (unit + ".json")
            if record.exists() and json.loads(record.read_text())["previous"] != str(current):
                record.unlink()
                (GC / ("server-deploy-" + unit)).unlink(missing_ok=True)
        event("confirmed", current)
    else:
        raise ValueError("Unknown deployment action")


if __name__ == "__main__":
    os.umask(0o077)
    config = json.loads(Path(sys.argv[1]).read_text())
    helpers = runpy.run_path(config["sqlite"])
    prepare, integrity = helpers["prepare"], helpers["integrity"]
    main(config, sys.argv[2], sys.argv[3:])
