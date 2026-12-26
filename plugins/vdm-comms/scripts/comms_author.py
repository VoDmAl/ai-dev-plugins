# -*- coding: utf-8 -*-
"""comms_author — which session drafts a letter: `<project>/<session id>`.

`comms-new.py` writes it as `drafted-by:` at the one moment it is known, the
birth of the file (crystal `owner-text-drafted-by`). A text that left from the
owner's account reads "from: me" to every session that finds it later, and an
agent's draft was quoted back as the owner's own words.

The project goes by the name intercom gives it — `intercom_identity` in the vdm
plugin's intercom-common.sh: `intercom.identity` of the project's config, then
the last segment of the `origin` remote, then the directory's name. A plugin
cannot call another's library, so the order is repeated here, and
tests/comms.test.sh compares the two answers.

The session id is whole: it is the name of the transcript, and what the kept
versions (`comms_versions.py`) and an intercom letter's `from-session:` carry.

No session known — a person ran the script, a harness that names none — and
there is no answer, not half of one: a project alone does not say an agent
drafted the letter. Nor is there one for a session standing outside git and
outside the letter's project: a directory it happened to be in is no project.
"""
from __future__ import annotations

import json
import os
import re
import subprocess

SESSION_ENV = "CLAUDE_CODE_SESSION_ID"
SESSION_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9_-]*")


def _git(base, *args):
    try:
        run = subprocess.run(["git", "-C", base] + list(args), capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.SubprocessError, UnicodeDecodeError):
        return ""
    return run.stdout.strip() if run.returncode == 0 else ""


def _configured(top):
    """`intercom.identity` of the config `resolve_config_path` (lib/config-path.sh) picks."""
    harness = ".qwen" if (not os.path.isdir(os.path.join(top, ".claude"))
                          and os.path.isdir(os.path.join(top, ".qwen"))) else ".claude"
    try:
        with open(os.path.join(top, harness, "vdm-plugins.json"), encoding="utf-8") as fh:
            value = json.load(fh)["intercom"]["identity"]
    except (OSError, ValueError, KeyError, TypeError):
        return ""
    return value if isinstance(value, str) else ""


def _slug(url):
    """The last segment of a remote's URL, as `_intercom_slug_from_url` cuts it."""
    url = url[:-len(".git")] if url.endswith(".git") else url
    url = url[:-1] if url.endswith("/") else url
    return url.rsplit("/", 1)[-1].rsplit(":", 1)[-1]


def project(project_root, cwd):
    """→ the name of the project the session stands in, or None. From anywhere
    inside the letter's project it is that project; a session writing into
    another project's tree goes by its own."""
    root, here = os.path.realpath(project_root), os.path.realpath(cwd)
    inside = here == root or here.startswith(root.rstrip(os.sep) + os.sep)
    base = root if inside else here
    top = _git(base, "rev-parse", "--show-toplevel")
    if not top and (not inside or base in (os.sep, os.path.realpath(os.path.expanduser("~")))):
        return None
    name = (_configured(top or base) or _slug(_git(base, "remote", "get-url", "origin"))
            or os.path.basename(top or base))
    return " ".join(name.lower().split()) or None


def drafted_by(project_root, cwd):
    """→ `<project>/<session id>`, or None when either is not known."""
    session = os.environ.get(SESSION_ENV) or ""
    if not SESSION_RE.fullmatch(session):
        return None
    name = project(project_root, cwd)
    return "%s/%s" % (name, session) if name else None
