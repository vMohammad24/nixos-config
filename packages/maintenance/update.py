import argparse
import json
import os
import re
from pathlib import Path
import subprocess as sp
import sys
import tempfile
import time


def run(*args, capture=False, **kwargs):
    return sp.run(args, check=True, text=True, stdout=sp.PIPE if capture else None, **kwargs).stdout


def read(*args):
    return run(*args, capture=True).strip()


def inputs():
    lock = json.loads(Path("flake.lock").read_text())
    nodes = lock["nodes"]
    return {name: nodes[key]["locked"] for name, key in nodes[lock["root"]]["inputs"].items()}


def build(host, output):
    start = time.monotonic()
    path = read("nix", "build", "--no-update-lock-file", "--print-out-paths",
                "--out-link", output, f".#nixosConfigurations.{host}.config.system.build.toplevel")
    elapsed = int(time.monotonic() - start)
    print(f"{host} built in {elapsed}s", flush=True)
    metrics = Path("/run/desktop-benchmark")
    if host == "main-desktop" and os.access(metrics, os.W_OK):
        with tempfile.NamedTemporaryFile(dir=metrics, delete=False, mode="w") as f:
            f.write(f"desktop_build_duration_seconds {elapsed}\n")
        os.chmod(f.name, 0o644)
        os.replace(f.name, metrics / "build.prom")
    return path


def validate(tmp, compare):
    run("alejandra", "--check", *read("git", "ls-files", "*.nix").splitlines())
    run("git", "diff", "--check", "HEAD")
    run("nix", "flake", "check", "--no-update-lock-file")
    for host in ("server", "main-desktop"):
        attr = f".#nixosConfigurations.{host}.config.system.build.toplevel"
        old = compare.get(host)
        if old:
            plan = sp.run(["nix", "build", "--no-link", "--dry-run", attr],
                          check=True, text=True, stderr=sp.PIPE)
            for line in plan.stderr.splitlines():
                count = re.search(r"(\d+) derivations will be built", line)
                if count and int(count[1]) >= 100:
                    print(f"Large rebuild on {host}", flush=True)
                if "derivations will be built" in line or "paths will be fetched" in line:
                    print(line, flush=True)
        new = build(host, tmp / host)
        if old and old != new:
            diff = run("nvd", "diff", old, new, capture=True)
            print(diff)
            print("Kernel, compositor and graphics changes")
            for line in diff.splitlines():
                if any(p in line.lower() for p in ("linux-", "mesa", "hyprland", "amdvlk", "rocm", "vulkan", "nvidia")):
                    print(line)
            if len(diff.splitlines()) > 100:
                print("Large change. Review the closure diff before switching.")


def test(args, tmp, patch):
    original = inputs()
    flake = Path("flake.nix")
    for line in flake.read_text().splitlines():
        if re.search(r"[0-9a-f]{40}", line):
            print("Review pin", line.strip(), flush=True)
    if args.check:
        validate(tmp, {})
        return
    old = {host: build(host, tmp / ("old-" + host)) for host in ("server", "main-desktop")}
    base = Path("flake.lock").read_bytes()
    if args.probe_git_pins:
        trial, count = re.subn(r'(git\+https://[^"?]+)\?rev=[0-9a-f]{40}"', r'\1"', flake.read_text())
        if not count:
            raise ValueError("No git URL revision pins found")
        flake.write_text(trial)
        run("nix", "flake", "lock")
        validate(tmp, old)
        print("Git revision pins can be removed together for this build.")
        return
    changed = args.inputs or list(original)
    try:
        run("nix", "flake", "update", *args.inputs)
        candidate = Path("flake.lock").read_bytes()
        changed = [key for key, value in inputs().items() if original.get(key) != value]
        print("Changed direct inputs", ", ".join(changed) or "none", flush=True)
        validate(tmp, old)
    except sp.CalledProcessError:
        if args.diagnose and len(changed) > 1:
            for key in changed:
                Path("flake.lock").write_bytes(base)
                try:
                    run("nix", "flake", "update", key)
                    validate(tmp, {})
                except sp.CalledProcessError:
                    print(f"Failed independently: {key}", flush=True)
                else:
                    print(f"Passed independently: {key}", flush=True)
        raise
    if candidate != Path("flake.lock").read_bytes():
        raise RuntimeError("Lock changed during validation")
    diff = run("git", "diff", "--", "flake.lock", capture=True)
    if diff:
        patch.write_text(diff)
        print(f"Validated patch saved to {patch}")


def main():
    parser = argparse.ArgumentParser(description="Validate NixOS changes in a disposable worktree")
    parser.add_argument("inputs", nargs="*", help="input names, default all")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--probe-git-pins", action="store_true", help="trial unpinned Git URLs in isolation")
    mode.add_argument("--check", action="store_true", help="validate current checkout without updating")
    parser.add_argument("--diagnose", action="store_true", help="retry changed inputs separately on failure")
    parser.add_argument("--ntfy", action="store_true", help="also notify the LAN server-maintenance topic")
    args = parser.parse_args()
    root = Path(read("git", "rev-parse", "--show-toplevel"))
    os.chdir(root)
    if not Path("flake.nix").exists() or not Path("hosts/main-desktop").is_dir():
        parser.error("run inside nixos-config")
    if set(args.inputs) - inputs().keys() or ((args.check or args.probe_git_pins) and args.inputs):
        parser.error("select valid input names or use a validation mode alone")
    scope = ", ".join(args.inputs) or ("current tree" if args.check else "Git pins" if args.probe_git_pins else "all inputs")
    result = f"Validation failed for {scope}"
    try:
        with tempfile.TemporaryDirectory(prefix="nixos-update-") as directory:
            tmp = Path(directory)
            tree = tmp / "tree"
            patch = Path(read("git", "rev-parse", "--absolute-git-dir")) / f"update-{time.time_ns()}.patch"
            changes = run("git", "diff", "--binary", "HEAD", capture=True)
            run("git", "worktree", "add", "--detach", tree, "HEAD")
            try:
                os.chdir(tree)
                if changes:
                    run("git", "apply", "--index", "-", input=changes)
                test(args, tmp, patch)
                result = f"Both NixOS systems passed validation for {scope}"
            finally:
                os.chdir(root)
                run("git", "worktree", "remove", "--force", tree)
    finally:
        print(result, flush=True)
        sp.run(["notify-send", "NixOS", result], check=False)
        if args.ntfy:
            sp.run(["curl", "-fsS", "--max-time", "10", "-o", "/dev/null", "--data-binary",
                    result, "https://ntfy.lan.vmohammad.dev/server-maintenance"], check=False)


if __name__ == "__main__":
    try:
        main()
    except sp.CalledProcessError as error:
        print(error, file=sys.stderr)
        sys.exit(1)
