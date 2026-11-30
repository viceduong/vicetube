"""Fetch the IPAs of a CI run and record exactly how they were built.

The app is developed on Windows, so every binary comes from the macOS runner in
`.github/workflows/ios-build.yml`. This tool closes the loop: it waits for a run
to finish, downloads the artifact, unpacks the `.ipa` files next to a
`manifest.json`, and stamps that manifest with the commit, the toolchain the
runner reported and the entitlements each variant carries — so a build months
from now can still be traced back to its inputs.

Usage
-----
    python tools/ci/fetch_ipa.py                 # newest run on main
    python tools/ci/fetch_ipa.py --run 46406642099
    python tools/ci/fetch_ipa.py --wait          # block until the run completes
    python tools/ci/fetch_ipa.py --logs          # also keep the raw job logs

Authentication uses the machine's git credential store (`git credential fill`
for github.com); supply `GH_TOKEN` to override. The token is never printed.
Requires only the standard library.
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import os
import plistlib
import re
import subprocess
import sys
import time
import urllib.request
import zipfile
from pathlib import Path

OWNER_REPO = "viceduong/vicetube"
USER_AGENT = "vicetube-fetch-ipa"
POLL_SECONDS = 10
POLL_LIMIT = 180


# --------------------------------------------------------------------------- API


def token() -> str:
    """A GitHub token from the environment or the machine credential store."""
    if os.environ.get("GH_TOKEN"):
        return os.environ["GH_TOKEN"]
    out = subprocess.run(
        ["git", "credential", "fill"],
        input="protocol=https\nhost=github.com\n\n",
        capture_output=True,
        text=True,
        env={**os.environ, "GIT_TERMINAL_PROMPT": "0"},
    ).stdout
    for line in out.splitlines():
        if line.startswith("password="):
            return line.split("=", 1)[1]
    sys.exit("no GitHub credential found; set GH_TOKEN or run `git credential fill`")


def api(path: str) -> dict:
    request = urllib.request.Request(
        f"https://api.github.com/repos/{OWNER_REPO}{path}",
        headers={
            "Authorization": f"token {token()}",
            "Accept": "application/vnd.github+json",
            "User-Agent": USER_AGENT,
        },
    )
    with urllib.request.urlopen(request) as response:
        return json.load(response)


class _StripAuthOnRedirect(urllib.request.HTTPRedirectHandler):
    """Drop the token when the API redirects to signed blob storage.

    Artifact downloads 302 to an Azure URL that is already signed; forwarding the
    Authorization header makes that signature invalid.
    """

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        redirected = super().redirect_request(req, fp, code, msg, headers, newurl)
        if redirected is not None and "api.github.com" not in newurl:
            redirected.remove_header("Authorization")
            redirected.unredirected_hdrs.pop("Authorization", None)
        return redirected


def download(url: str) -> bytes:
    request = urllib.request.Request(
        url, headers={"Authorization": f"token {token()}", "User-Agent": USER_AGENT}
    )
    opener = urllib.request.build_opener(_StripAuthOnRedirect)
    with opener.open(request) as response:
        return response.read()


# ----------------------------------------------------------------------- runs


def newest_run() -> dict:
    return api("/actions/runs?per_page=1")["workflow_runs"][0]


def wait_for(run_id: int) -> dict:
    for _ in range(POLL_LIMIT):
        run = api(f"/actions/runs/{run_id}")
        print(f"{run['status']} {run['conclusion'] or ''}".rstrip(), flush=True)
        if run["status"] == "completed":
            return run
        time.sleep(POLL_SECONDS)
    sys.exit(f"run {run_id} did not finish in {POLL_LIMIT * POLL_SECONDS}s")


# --------------------------------------------------------------------- toolchain

TOOLCHAIN_PATTERNS = {
    "xcode": re.compile(r"Xcode (\d+\.\d+(?:\.\d+)?)"),
    "xcode_path": re.compile(r"(/Applications/Xcode[\w.]*\.app/Contents/Developer)"),
    "ios_sdk": re.compile(r"^(\d+\.\d+)$"),
    "xcodegen": re.compile(r"Version: (\d+\.\d+\.\d+)"),
}

ANSI = re.compile(r"\x1b\[[0-9;]*m")
TIMESTAMP = re.compile(r"^\d{4}-\d{2}-\d{2}T[\d:.]+Z ?")


def clean_log(text: str) -> str:
    """Strip ANSI colour and Actions' timestamp prefix from every line."""
    return "\n".join(
        TIMESTAMP.sub("", ANSI.sub("", line)).rstrip() for line in text.splitlines()
    )


def toolchain(logs: dict[str, str]) -> dict[str, str]:
    """Pull the runner's reported versions out of its own job log."""
    found: dict[str, str] = {}
    for name, text in logs.items():
        if "toolchain" not in name and "XcodeGen" not in name:
            continue
        cleaned = clean_log(text)
        for key, pattern in TOOLCHAIN_PATTERNS.items():
            if key in found:
                continue
            match = pattern.search(cleaned, re.MULTILINE)
            if match:
                found[key] = match.group(1)
    return found


def job_logs(run_id: int) -> dict[str, str]:
    payload = download(f"https://api.github.com/repos/{OWNER_REPO}/actions/runs/{run_id}/logs")
    logs: dict[str, str] = {}
    with zipfile.ZipFile(io.BytesIO(payload)) as archive:
        for name in archive.namelist():
            if not name.endswith("/"):
                logs[Path(name).stem] = archive.read(name).decode("utf-8", "replace")
    return logs


def write_logs(directory: Path, logs: dict[str, str]) -> None:
    directory.mkdir(parents=True, exist_ok=True)
    for name, text in logs.items():
        (directory / f"{name}.log").write_text(text, encoding="utf-8")


# A failed run is the case where the logs matter most, so the errors are lifted
# out of them rather than left for a human to grep: Swift reports a batch per
# build, and reading them off the console is the whole feedback loop.
ERROR_LINE = re.compile(r":\s*(error|warning):\s|\.swift:\d+:\d+: error:")


def failure_lines(logs: dict[str, str]) -> list[str]:
    """The compiler/linker diagnostics from a failed job, deduplicated."""
    seen: dict[str, None] = {}
    for name, text in logs.items():
        for line in clean_log(text).splitlines():
            if ERROR_LINE.search(line):
                seen.setdefault(line.strip(), None)
    return list(seen)


# -------------------------------------------------------------------- artifacts


def inspect_ipa(data: bytes) -> dict:
    """Read what a build actually shipped, straight out of the archive."""
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        info = plistlib.loads(archive.read("Payload/Vicetube.app/Info.plist"))
        binary = archive.read("Payload/Vicetube.app/Vicetube")
        scenes = list(
            info.get("UIApplicationSceneManifest", {})
            .get("UISceneConfigurations", {})
            .keys()
        )
    # The entitlement keys only exist in the Mach-O when a signer embedded them,
    # so their presence is a reliable check that ldid did its job.
    claims = [
        claim
        for claim in ("carplay-audio", "carplay-video")
        if f"com.apple.developer.{claim}".encode() in binary
    ]
    return {
        "bundle_id": info.get("CFBundleIdentifier"),
        "version": info.get("CFBundleVersion"),
        "minimum_os": info.get("MinimumOSVersion"),
        "background_modes": info.get("UIBackgroundModes", []),
        "scene_roles": scenes,
        "entitlements": claims,
        "executable_bytes": len(binary),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", type=int, help="run id; defaults to the newest run")
    parser.add_argument("--wait", action="store_true", help="block until the run finishes")
    parser.add_argument("--logs", action="store_true", help="keep the raw job logs")
    parser.add_argument("--out", type=Path, help="output directory (default outputs/<sha>)")
    args = parser.parse_args()

    run = api(f"/actions/runs/{args.run}") if args.run else newest_run()
    if args.wait and run["status"] != "completed":
        run = wait_for(run["id"])

    logs = job_logs(run["id"])
    out_dir = args.out or Path("outputs") / run["head_sha"][:7]
    out_dir.mkdir(parents=True, exist_ok=True)
    failed = run["conclusion"] != "success"
    if args.logs or failed:
        write_logs(out_dir / "logs", logs)

    if failed:
        print(f"run {run['id']} {run['status']}/{run['conclusion']}: {run['html_url']}")
        for line in failure_lines(logs):
            print(f"  {line}")
        sys.exit(f"logs in {out_dir}/logs")

    builds = []
    for artifact in api(f"/actions/runs/{run['id']}/artifacts")["artifacts"]:
        payload = download(artifact["archive_download_url"])
        with zipfile.ZipFile(io.BytesIO(payload)) as archive:
            for name in archive.namelist():
                if not name.endswith(".ipa"):
                    continue
                data = archive.read(name)
                target = out_dir / Path(name).name
                target.write_bytes(data)
                builds.append(
                    {
                        "ipa": target.name,
                        "bytes": len(data),
                        "sha256": hashlib.sha256(data).hexdigest(),
                        **inspect_ipa(data),
                    }
                )

    manifest = {
        "commit": run["head_sha"],
        "ref": run["head_branch"],
        "workflow": run["name"],
        "run_id": run["id"],
        "run_attempt": run["run_attempt"],
        "run_url": run["html_url"],
        "created_at": run["created_at"],
        "toolchain": toolchain(logs),
        "builds": sorted(builds, key=lambda build: build["ipa"]),
    }
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"{out_dir}/manifest.json")
    for build in manifest["builds"]:
        print(f"  {build['ipa']}: {build['bytes']} bytes, entitlements {build['entitlements'] or 'none'}")


if __name__ == "__main__":
    main()
