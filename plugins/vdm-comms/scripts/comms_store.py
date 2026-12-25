"""comms_store — why a folder of this machine's own cannot be reached.

~/.claude/vdm may be a link to a folder on a volume that is not up yet. The vdm
plugin answers this for its own readers (lib/path-down.sh there, crystal
vdm-store-unreachable); a plugin cannot call another's library, so the part this
one needs is here: name the link, instead of "no versions" and "No such file".
"""
from __future__ import annotations

import os


def unreachable(path):
    """→ why `path` cannot be reached — a link on the way leads nowhere, something
    on the way is no folder or is closed to this user, or it is not there and this
    user could not make it (a volume not mounted) — or None. A path that is simply
    not there is reachable: nobody has written it yet."""
    path = os.path.abspath(path)
    at = path
    while not os.path.lexists(at):
        at = os.path.dirname(at)
    if not os.path.exists(at):
        return "%s is a link to %s, which cannot be reached" % (at, os.readlink(at))
    if not os.path.isdir(at):
        return "%s is not a folder" % at
    if not os.access(at, os.X_OK | (os.R_OK if at == path else 0)):
        return "%s cannot be read by this user" % at
    if at != path and not os.access(at, os.W_OK):
        return "%s is not there, and nothing can be created in %s" % (path, at)
    return None
