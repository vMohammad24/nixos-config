import argparse
from functools import cache
import json
import os
import re
from pathlib import Path
import subprocess as sp
import sys
import tempfile
import time


BLOCKLISTS = {
    "hagezi-pro": "main",
    "hagezi-tif": "main",
    "hagezi-whitelist-referral": "main",
    "windows-spy-blocker-hosts": "master",
}


def run(*args, capture=False, **kwargs):
    return sp.run(args, check=True, text=True, stdout=sp.PIPE if capture else None, **kwargs).stdout


def read(*args):
    return run(*args, capture=True).strip()


def inputs():
    lock = json.loads(Path("flake.lock").read_text())
    nodes = lock["nodes"]
    return {name: nodes[key]["locked"] for name, key in nodes[lock["root"]]["inputs"].items()}


@cache
def branch_head(repo, branch):
    ref = f"refs/heads/{branch}"
    result = read("git", "ls-remote", "--exit-code", f"https://github.com/{repo}.git", ref)
    if not re.fullmatch(r"[0-9a-f]{40}\t" + re.escape(ref), result):
        raise ValueError(f"Invalid revision for {repo} {branch}")
    return result.split()[0]


BLENDER_PINS = Path("packages/blender/addons.json")
GLTF_LOCK = Path("packages/blender/gltf-transform-lock.json")
BLENDER_ADDONS = (
    "animall", "bake_shape_keys", "bake_to_single_material", "bhimax_render_farm", "camera_shakify",
    "editable_motion_paths", "erik_kinetic_studio", "export_camera_animation",
    "io_scene_psk_psa", "looptools", "node_to_python", "point_cloud_io", "print3d_toolbox",
    "render_profiler",
    "retarget", "scenetrace", "script_launcher", "tissue",
)


def update_gltf_transform():
    name = "@gltf-transform/cli"
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        package = dict(name="gltf-transform-tools", version="1.0.0", private=True, dependencies={name: "latest"})
        (root / "package.json").write_text(json.dumps(package))
        run("npm", "install", "--package-lock-only", "--ignore-scripts", "--no-audit", "--no-fund",
            "--no-update-notifier", "--registry=https://registry.npmjs.org", "--cache", root / "cache", cwd=root)
        lock = json.loads((root / "package-lock.json").read_text())
        version = lock["packages"][f"node_modules/{name}"]["version"]
        for path, item in lock["packages"].items():
            if path and (not item.get("integrity") or not item.get("resolved", "").startswith("https://registry.npmjs.org/")):
                raise ValueError(f"Unexpected npm source for {path}")
        lock["packages"][""]["dependencies"][name] = version
        GLTF_LOCK.write_text(json.dumps(lock, indent=2, ensure_ascii=False) + "\n")


def update_blender_addons(manifest):
    def fetch(url):
        return json.loads(read("curl", "-fsSL", "--retry", "2", "--max-time", "45", url))

    version = re.search(r"blender-(\d+\.\d+\.\d+)\.sha256$", manifest)[1]
    url = f"https://extensions.blender.org/api/v1/extensions/?platform=linux-x64&blender_version={version}"
    entries = {item["id"]: item for item in fetch(url)["data"] if item["type"] == "add-on"}
    extensions = {}
    for name in BLENDER_ADDONS:
        item = entries[name]
        digest = item["archive_hash"].removeprefix("sha256:")
        if not re.fullmatch(r"[a-f0-9]{64}", digest) or not item["archive_url"].startswith("https://extensions.blender.org/"):
            raise ValueError(f"Unexpected Blender archive for {name}")
        extensions[name] = dict(version=item["version"], url=item["archive_url"], sha256=digest)
    release = fetch("https://pypi.org/pypi/mcp-for-blender/json")
    source, = [item for item in release["urls"] if item["packagetype"] == "sdist" and not item["yanked"]]
    mcp = dict(version=release["info"]["version"], url=source["url"], sha256=source["digests"]["sha256"])
    rev = branch_head("rlguy/Blender-FLIP-Fluids", "master")
    url = f"https://codeload.github.com/rlguy/Blender-FLIP-Fluids/tar.gz/{rev}"
    with tempfile.TemporaryDirectory() as tmp:
        archive = Path(tmp) / "flip-fluids.tar.gz"
        run("curl", "-fsSL", "--retry", "2", "--max-time", "180", "-o", archive, url)
        digest = read("nix", "hash", "file", "--base16", archive)
    pins = dict(extensions=extensions, mcp=mcp, flip_fluids=dict(rev=rev, sha256=digest))
    BLENDER_PINS.write_text(json.dumps(pins, indent=2, sort_keys=True) + "\n")


@cache
def blender_release():
    root = "https://download.blender.org/release/"

    def listing(url):
        return read("curl", "-fsSL", "--retry", "2", "--max-time", "30", url)

    def version(value):
        return tuple(map(int, value.split(".")))

    branches = re.findall(r'href="Blender(\d+\.\d+)/"', listing(root))
    for branch in sorted(set(branches), key=version, reverse=True):
        url = f"{root}Blender{branch}/"
        files = listing(url)
        versions = re.findall(r'href="blender-(\d+\.\d+\.\d+)-linux-x64\.tar\.xz"', files)
        for release in sorted(versions, key=version, reverse=True):
            manifest = f"blender-{release}.sha256"
            if release.startswith(branch + ".") and f'href="{manifest}"' in files:
                return url + manifest
    raise ValueError("No stable Blender Linux x64 release found")


def update(names):
    flake = Path("flake.nix")
    text = flake.read_text()
    if not names or "blender" in names:
        current = inputs()["blender"]["url"]
        if text.count(f'"file+{current}"') != 1:
            raise ValueError("Expected one pinned Blender checksum URL")
        manifest = blender_release()
        update_blender_addons(manifest)
        update_gltf_transform()
        text = text.replace(f'"file+{current}"', f'"file+{manifest}"')
    for name, branch in BLOCKLISTS.items():
        if names and name not in names:
            continue
        pattern = (rf'\b{re.escape(name)}\s*=\s*\{{\s*url\s*=\s*"file\+https://raw\.githubusercontent\.com/'
                   r'([\w.-]+/[\w.-]+)/([0-9a-f]{40})(?=/)')
        matches = list(re.finditer(pattern, text))
        if len(matches) != 1:
            raise ValueError(f"Expected one pinned GitHub URL for {name}")
        match = matches[0]
        rev = branch_head(match[1], branch)
        text = text[:match.start(2)] + rev + text[match.end(2):]
    if text != flake.read_text():
        flake.write_text(text)
    run("nix", "flake", "update", *names)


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


def test(args, tmp):
    original = inputs()
    flake = Path("flake.nix")
    for line in flake.read_text().splitlines():
        if re.search(r"[0-9a-f]{40}", line):
            print("Review pin", line.strip(), flush=True)
    if args.check:
        validate(tmp, {})
        return
    old = {host: build(host, tmp / ("old-" + host)) for host in ("server", "main-desktop")}
    files = (flake, Path("flake.lock"), BLENDER_PINS, GLTF_LOCK)
    base = {path: path.read_bytes() for path in files}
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
        update(args.inputs)
        candidate = [path.read_bytes() for path in files]
        changed = [key for key, value in inputs().items() if original.get(key) != value]
        print("Changed direct inputs", ", ".join(changed) or "none", flush=True)
        validate(tmp, old)
    except sp.CalledProcessError:
        if args.diagnose and len(changed) > 1:
            for key in changed:
                for path, data in base.items():
                    path.write_bytes(data)
                try:
                    update([key])
                    validate(tmp, {})
                except sp.CalledProcessError:
                    print(f"Failed independently: {key}", flush=True)
                else:
                    print(f"Passed independently: {key}", flush=True)
        raise
    if candidate != [path.read_bytes() for path in files]:
        raise RuntimeError("Flake changed during validation")
    return run("git", "diff", "--binary", "--", *files, capture=True)


def main():
    parser = argparse.ArgumentParser(description="Apply flake updates after checking and building both hosts in a disposable worktree")
    parser.add_argument("inputs", nargs="*", help="input names, default all")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--probe-git-pins", action="store_true", help="trial unpinned Git URLs in isolation")
    mode.add_argument("--check", action="store_true", help="validate current checkout without updating")
    mode.add_argument("--blocklists", action="store_true", help="update only Unbound blocklists")
    parser.add_argument("--diagnose", action="store_true", help="retry changed inputs separately on failure")
    parser.add_argument("--ntfy", action="store_true", help="also notify the LAN server-maintenance topic")
    args = parser.parse_args()
    root = Path(read("git", "rev-parse", "--show-toplevel"))
    os.chdir(root)
    if not Path("flake.nix").exists() or not Path("hosts/main-desktop").is_dir():
        parser.error("run inside nixos-config")
    if set(args.inputs) - inputs().keys() or ((args.check or args.probe_git_pins or args.blocklists) and args.inputs):
        parser.error("select valid input names or use a validation mode alone")
    if args.blocklists:
        args.inputs = list(BLOCKLISTS)
    scope = ", ".join(args.inputs) or ("current tree" if args.check else "Git pins" if args.probe_git_pins else "all inputs")
    result = f"Validation failed for {scope}"
    try:
        with tempfile.TemporaryDirectory(prefix="nixos-update-") as directory:
            tmp = Path(directory)
            tree = tmp / "tree"
            patch = Path(read("git", "rev-parse", "--absolute-git-dir")) / f"update-{time.time_ns()}.patch"
            head = read("git", "rev-parse", "HEAD")
            changes = run("git", "diff", "--binary", head, capture=True)
            run("git", "worktree", "add", "--detach", tree, head)
            try:
                os.chdir(tree)
                if changes:
                    run("git", "apply", "--index", "-", input=changes)
                baseline = read("git", "write-tree")
                diff = test(args, tmp)
            finally:
                os.chdir(root)
                run("git", "worktree", "remove", "--force", tree)
            result = f"Both NixOS systems passed validation for {scope}"
            if diff:
                patch.write_text(diff)
                result = f"Validated {scope} but could not apply the update. Patch saved to {patch}"
                if read("git", "rev-parse", "HEAD") != head or sp.run(["git", "diff", "--quiet", baseline, "--"]).returncode:
                    sys.exit("Checkout changed during validation. Leaving it untouched.")
                run("git", "apply", "-", input=diff)
                result = f"Validated and applied updates for {scope}"
            elif diff == "":
                result = f"Both NixOS systems passed validation. No updates for {scope}"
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
