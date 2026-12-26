"""layer_write.py — replacing a file every session on the machine is given.

`~/.claude/vdm/` holds two such files: the rules layer (rules.md) and the facts
about the owner (owner.md). Parallel sessions write them, Syncthing carries them
between machines, and nothing keeps their versions. What is the same for both
lives here once: the fingerprint, the question to Syncthing, the version kept in
`history/` and the one rename. What each file must hold is its writer's own.

@see plugins/vdm/scripts/rules-write.py, plugins/vdm/scripts/owner-write.py
@see docs/tasks/hq-lessons-core/workitem.md — DL #20
"""

import datetime
import glob
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile


def live_path(name):
    return os.path.join(os.path.expanduser("~"), ".claude", "vdm", name)


def fingerprint(path):
    try:
        with open(path, "rb") as fh:
            return hashlib.sha256(fh.read()).hexdigest()
    except FileNotFoundError:
        return "absent"


def sync_refusal(path, cmd, who):
    """A reason not to write, or None. Codes of `syncthing-caught-up`: 0 nothing
    coming, 1 changes coming, 2 not in Syncthing, 3 cannot tell — only 1 refuses,
    3 is said; no command, no check (as git-guard-prepare asks it). `cmd` — the
    command to ask instead, or `off`; `who` — the writer, for what is said."""
    base = os.path.basename(path)
    stem, suffix = os.path.splitext(base)
    copies = sorted(glob.glob(os.path.join(os.path.dirname(path), glob.escape(stem) + ".sync-conflict-*" + suffix)))
    if copies:
        return ("a Syncthing conflict copy lies beside the file: %s — another machine's edit is not in the "
                "text the rewrite was made from; merge it into %s, then read the file again"
                % (", ".join(os.path.basename(c) for c in copies), base))
    cmd = cmd or shutil.which("syncthing-caught-up")
    if not cmd or cmd == "off":
        return None
    try:
        rc = subprocess.run([cmd, "--fast", path], capture_output=True, text=True, timeout=30).returncode
    except (OSError, subprocess.TimeoutExpired):
        return None
    if rc == 1:
        return "Syncthing has changes to the file on the way — wait until they land, then read it again"
    if rc == 3:
        print("%s: Syncthing cannot tell whether changes are coming; writing anyway" % who, file=sys.stderr)
    return None


def _keep_version(path, base, session, keep):
    """Copy the live file into history/, or None when it is no longer `base`.
    The versions of one file are counted apart from the other's: the glob is by
    its name, so neither pushes the other's out."""
    hist = os.path.join(os.path.dirname(path), "history")
    os.makedirs(hist, exist_ok=True)
    stem = os.path.splitext(os.path.basename(path))[0]
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    tag = re.sub(r"[^A-Za-z0-9-]", "", session or "")[:8] or "unknown"
    dest = os.path.join(hist, "%s-%s-%s.md" % (stem, stamp, tag))
    n = 1
    while os.path.exists(dest):
        n += 1
        dest = os.path.join(hist, "%s-%s-%s-%d.md" % (stem, stamp, tag, n))
    shutil.copy2(path, dest)
    if fingerprint(dest) != base:
        os.remove(dest)
        return None
    versions = sorted(glob.glob(os.path.join(hist, glob.escape(stem) + "-*.md")))
    for old in versions[:-keep] if keep > 0 else []:
        os.remove(old)
    return dest


def _rename_over(path, text):
    """Replace the file in one rename, keeping its mode."""
    mode = 0o644
    try:
        mode = os.stat(path).st_mode & 0o777
    except FileNotFoundError:
        os.makedirs(os.path.dirname(path), exist_ok=True)
    stem = os.path.splitext(os.path.basename(path))[0]
    fd, tmp = tempfile.mkstemp(prefix=".%s-" % stem, dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.remove(tmp)
        raise


def install(path, text, base, session, keep):
    """(written, the version kept or None). Not written — the file is no longer
    `base`: the checks before this take seconds, Syncthing's up to thirty."""
    saved = None
    if base == "absent":
        if fingerprint(path) != "absent":
            return False, None
    else:
        try:
            saved = _keep_version(path, base, session, keep)
        except FileNotFoundError:
            return False, None
        if saved is None:
            return False, None
    _rename_over(path, text)
    return True, saved
