"""Select macOS checks from the full push or pull request diff."""
import json
import os
import subprocess
from pathlib import Path


def needs_macos(event):
    if pr := event.get("pull_request"):
        revisions = f"{pr['base']['sha']}...{pr['head']['sha']}"
    elif event.get("before") and event["before"] != "0" * 40:
        revisions = f"{event['before']}..{event['after']}"
    else:
        return True  # Manual run or new branch without a comparison base.

    # Only a clean diff can skip macOS. Missing history must run both jobs.
    diff = ["git", "diff", "--quiet", "--no-renames", revisions]
    shared = [
        "macos/", "script/", "LICENSE", "gpt-niang-usage/*.mjs",
        "gpt-niang-usage/package-lock.json", "gpt-niang-usage/assets/gpt-dragon-niang-bust.png",
        "gpt-niang-usage/assets/*.wav", "gpt-niang-usage/assets/quotes*",
        "gpt-niang-usage/assets/CHARACTER-NOTICE.txt",
    ]
    if subprocess.run([*diff, "--", *shared]).returncode:
        return True

    # Windows releases also bump both versions. build-release.py checks they match.
    version = r'^  "version": "[0-9]+\.[0-9]+\.[0-9]+",[[:space:]]*$'
    return subprocess.run([
        *diff, "-I" + version, "--",
        "gpt-niang-usage/package.json", "gpt-niang-usage/.codex-plugin/plugin.json",
    ]).returncode != 0


if __name__ == "__main__":
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
    required = needs_macos(event)
    print(f"Run macOS checks: {required}")
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        print(f"macos={str(required).lower()}", file=output)
