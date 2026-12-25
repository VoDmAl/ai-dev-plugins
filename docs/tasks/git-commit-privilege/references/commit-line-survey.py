#!/usr/bin/env python3
"""Survey of the git-guard commit line across the projects of one machine.

Crystal `git-commit-privilege`, Next action 1: the facts the owner and the assistant need to choose the
principle by which a repository's agent gets `git commit` and `git push`.

Reads, read-only:
  * the harness transcripts (default ~/.claude/projects, *.jsonl modified within --days):
      - every `!` command the owner ran (`<bash-input>`) and its output (`<bash-stdout>`/`<bash-stderr>`):
        runs of a prepared line (full form or short call), hand-typed `git commit`, `git push`;
      - every Bash call of the assistant that ran `git-guard-prepare` (a prepared line) or `git commit` /
        `git push` itself (blocked by the guard, or not);
      - record timestamps per session, to see sessions working in one tree at the same time;
  * the git-guard state (default ~/.local/state/vdm-git): how each line died (`.gone`: committed, replaced,
    expired, untraceable) and which still wait;
  * each project's repository: CI files, remote host, merges on the current branch, commits and authors
    within --days, correspondence-like directories.

Revised 2026-12-24 (step 17), because the first form misread what came after the grant:
  * under the grant the prep commits itself and prints `committed <sha>`, no short call — that was counted as
    a refusal. Now each such sha is a commit of the assistant's;
  * a push in the same call as a prep, a commit in a subagent, a call refused by the hook are read as what they are;
  * a resumed or forked conversation carries copies of the old records under a new session: every event is
    counted once, by the id of the call or, for the owner's `!`, by moment and command;
  * a commit belongs to the repository that holds its sha, a worktree to its main repository;
  * the harness deletes transcripts (`cleanupPeriodDays`), so the window starts no earlier than that: `window_days` in the report is what was really seen, `window_asked` what was asked for;
  * `coverage` per project is the positive control: the owner-named commits of `git log` in the window, and how
    many of them were found in the transcripts, by whom made.

Prints JSON on stdout: projects as P1..Pn, hosts as H1..Hn — no names, so the output can be quoted in the
crystal. With --names the mapping goes to stderr only, for the owner's eyes; never paste it into the repo
(Critical Rule 7).

Python 3.9 (the other machine runs 3.9): stdlib only.
Usage: python3 -I commit-line-survey.py [--days 30] [--jobs 4] [--transcripts DIR] [--state DIR] [--names]
"""
import argparse
import collections
import concurrent.futures
import datetime as dt
import glob
import html
import json
import os
import re
import statistics
import subprocess
import sys
import time

# Short calls lived in /tmp/vdm-git-<uid>/ before the state directory got its sh/ (both are read).
TOKEN_RE = re.compile(r'(?:/sh/|-commit-|/vdm-git-\d+/)(\d{10})-(\d+)(?:\.run-on-[^\s/]+?)?\.(?:sh|txt)')
SHORT_CALL_RE = re.compile(r'short call: sh \S*/(?:sh|vdm-git-\d+)/(\d{10})-(\d+)(?:\.run-on-[^\s/]+?)?\.sh')
COMMIT_OK_RE = re.compile(r'^\[[^\]\n]+ ([0-9a-f]{7,})\]', re.M)
# The helper's own word for a commit it made under the grant (2.30.0 … 2.39.0).
SELF_RE = re.compile(r'^(?:git-guard-prepare: ⚠ )?committed ([0-9a-f]{7,})[ ,]', re.M)
PUSH_OK_RE = re.compile(r'^\s*[ *+!-]?\s*(?:([0-9a-f]{7,})\.\.\.?([0-9a-f]{7,})|\[new (?:branch|tag|reference)\])\s+\S+\s+-> ', re.M)
PUSH_WHY_RE = re.compile(r'git-guard: BLOCKED — git push — ([^\n]+)')
CD_RE = re.compile(r"""(?:^|[;&|(\n]\s*)(?:cd|git\s+-C)\s+("[^"$]+"|'[^']+'|[^\s;&|$'"]+)""")
TS_RE = re.compile(r'"timestamp":"([0-9T:.\-]+)Z?"')
SID_RE = re.compile(r'"sessionId":"([0-9a-f\-]{36})"')
PREP_CMD_RE = re.compile(r'(?:^|[;&|(]\s*|\n\s*)(?:\S*/)?git-guard-prepare(?:\s|$)')
PREP_FLAG_RE = re.compile(r'\s+--(?:help|verify-last|check|pending)\b')
GIT_VERB_RE = {v: re.compile(r'(?:^|[;&|(]\s*|\n\s*)git\s+(?:-C\s+\S+\s+|-c\s+\S+\s+)*%s(?:\s|$)' % v)
               for v in ('commit', 'push')}
SHELL_C_RE = re.compile(r"""\b(?:ba|z)?sh\s+-[a-z]*c\s+(['"])(.*?)(?<!\\)\1(?=\s|$|[;&|)])""", re.S)
QUOTED_RE = re.compile(r"'[^']*'|\"(?:[^\"\\]|\\.)*\"")


def unquote(cmd):
    """Blank quoted strings, so `grep 'git commit'` is not read as a commit; the script of `bash -c '…'` stays."""
    cmd = SHELL_C_RE.sub(lambda m: '\n%s\n' % m.group(2), cmd)
    return QUOTED_RE.sub('""', cmd)


NEEDLES = ('bash-input', 'bash-stdout', 'git-guard-prepare', 'tool_result')
GIT_NEEDLE_RE = re.compile(r'git (?:-[cC] \S+ )*(?:commit|push)\b')  # `git -C "$d" commit` has no "git commit"


KINDS = ('runs', 'pushes', 'typed', 'preps', 'agent_git')


def parse_ts(s):
    s = s.rstrip('Z')
    try:
        return dt.datetime.fromisoformat(s[:26]).replace(tzinfo=dt.timezone.utc).timestamp()
    except ValueError:
        return None


def text_of(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        out = []
        for x in content:
            if isinstance(x, dict):
                if x.get('type') == 'text':
                    out.append(x.get('text', ''))
                elif x.get('type') == 'tool_result':
                    out.append(text_of(x.get('content')))
        return '\n'.join(out)
    return ''


def between(s, tag):
    m = re.search('<%s>(.*?)</%s>' % (tag, tag), s, re.S)
    return html.unescape(m.group(1)) if m else ''


def classify_commit(out):
    if COMMIT_OK_RE.search(out):
        return 'ok'
    low = out.lower()
    if 'you will be notified when it completes' in low:
        return 'backgrounded'
    for key, label in (
        ('changed after they were staged', 'paths-changed-after-staging'),
        ('index changed after this line', 'index-changed-after-prep'),
        ('branch moved after this line', 'branch-moved-after-prep'),
        ('staged by something other than this session', 'neighbour-staged-the-path'),
        ('conflict copy', 'sync-conflict-copy'),
        ('git-guard: interrupted', 'interrupted'),
        ('this line is void', 'void-line'),
        ('строка снята', 'void-line'),
        ('index.lock', 'index-lock-busy'),
        ('vdx doctor', 'hook-refused'),
        ('could not read log file', 'fatal-log-file'),
        ('no such file or directory', 'no-such-file'),
        ('nothing to commit', 'nothing-to-commit'),
        ('no changes added to commit', 'nothing-to-commit'),
        ('pre-commit', 'hook-refused'),
        ('gate', 'hook-refused'),
        ('blocked', 'hook-refused'),
    ):
        if key in low:
            return label
    return 'other-failure' if out.strip() else 'no-output'


def prep_refusal(out):
    low = out.lower()
    for key, label in (
        ('over this project\'s ceiling', 'subject-over-ceiling'),
        ('still waiting', 'a-line-still-waiting'),
        ('nothing staged', 'nothing-staged'),
        ('differs from the index', 'tree-differs-from-index'),
        ('hook error', 'project-hook'),
        ('swept in', 'previous-commit-swept-in'),
        ('not committed', 'previous-commit-swept-in'),
        ('syncthing conflict copies', 'sync-conflict-copies-in-git'),
        ('documents this commit may leave behind', 'docs-left-behind'),
        ('replacement character', 'replacement-character'),
        ('command not found: git-guard-prepare', 'helper-not-on-path'),
        ('was never run', 'earlier-line-never-run'),
        ('a commit of this session is being made', 'own-commit-running'),
        ('name the paths to commit', 'no-path-list-under-grant'),
        ('syncthing is still bringing', 'sync-not-caught-up'),
        ('conflict copy lies beside', 'sync-conflict-copy-beside'),
    ):
        if key in low:
            return label
    return 'other'


def void_reason(out):
    m = re.search(r'this line is void — ([^;\n]+)', out)
    if not m:
        return None
    r = m.group(1)
    for key in ('already committed', 'replaced', 'expired', 'cannot be traced', 'deleted outside'):
        if key in r:
            return key
    return 'other'


def classify_push(out):
    low = out.lower()
    if 'everything up-to-date' in low:
        return 'up-to-date'
    if PUSH_OK_RE.search(out):
        return 'ok'
    for key, label in (
        ('no configured push destination', 'no-remote'),
        ('does not appear to be a git repository', 'no-remote'),
        ('rejected', 'rejected'),
        ('has no upstream branch', 'no-upstream'),
    ):
        if key in low:
            return label
    return 'other-failure' if out.strip() else 'no-output'


def push_block_reason(why):
    """A fixed label: the hook's own words quote the command, and the report carries no names."""
    for key, label in (('only command of the call', 'not-the-only-command'),
                       ('stands between git and push', 'option-before-push'),
                       ('redirection', 'redirection'),
                       ('affects remote', 'no-push-grant')):
        if key in why:
            return label
    return 'other'


def push_shas(out):
    m = PUSH_OK_RE.search(out)
    return [g for g in m.groups() if g] if m else []


class Toplevel:
    def __init__(self):
        self.cache = {}

    def __call__(self, cwd):
        if not cwd:
            return None
        if cwd in self.cache:
            return self.cache[cwd]
        top = None
        real, cwd = cwd, re.sub(r'/\.(?:claude/worktrees|git)(?:/.*)?$', '', cwd)
        while cwd not in ('', '/') and not os.path.isdir(cwd):
            cwd = os.path.dirname(cwd)
        if os.path.isdir(cwd):
            try:
                r = subprocess.run(['git', '-C', cwd, 'rev-parse', '--show-toplevel'],
                                   capture_output=True, text=True, timeout=10)
                if r.returncode == 0:
                    top = r.stdout.strip()
                    c = subprocess.run(['git', '-C', cwd, 'rev-parse', '--git-common-dir'],
                                       capture_output=True, text=True, timeout=10).stdout.strip()
                    if os.path.isabs(c) and os.path.basename(c) == '.git':
                        top = os.path.dirname(c)
            except Exception:
                pass
        self.cache[real] = top or real
        return self.cache[real]


def scan_file(args):
    """Every event of one transcript, with the directory it ran in; projects are resolved by the caller."""
    f, since = args
    sub = '/subagents/' in f
    ev = {k: [] for k in KINDS}
    activity = collections.defaultdict(set)  # (cwd, sid) -> minutes
    pending = None   # the owner's `!` awaiting its <bash-stdout>
    calls = {}       # tool_use id -> (what, sid, cwd, ts, cmd)
    sid_file = None
    try:
        fh = open(f, encoding='utf-8', errors='replace')
    except OSError:
        return ev, {}
    with fh:
        for line in fh:
            m = TS_RE.search(line)
            ts = parse_ts(m.group(1)) if m else None
            if ts is not None and ts < since:
                continue
            has = [n for n in NEEDLES if n in line]
            if GIT_NEEDLE_RE.search(line):
                has.append('git')
            if has == ['tool_result'] and not calls:
                has = []
            if not has:
                if ts is not None and not sub:
                    ms = SID_RE.search(line)
                    mc = re.search(r'"cwd":"([^"]+)"', line)
                    if ms and mc:
                        sid_file = ms.group(1)
                        activity[(mc.group(1), sid_file)].add(int(ts // 60))
                continue
            try:
                o = json.loads(line)
            except ValueError:
                continue
            sid, cwd = o.get('sessionId') or sid_file, o.get('cwd')
            if ts is not None and sid and cwd and not sub:
                activity[(cwd, sid)].add(int(ts // 60))
            content = (o.get('message') or {}).get('content')
            if o.get('type') == 'user' and isinstance(content, str) and ts is not None:
                if '<bash-input>' in content[:40]:
                    pending = dict(sid=sid, cwd=cwd, ts=ts, cmd=between(content, 'bash-input'))
                elif '<bash-stdout>' in content and pending:
                    out = between(content, 'bash-stdout') + '\n' + between(content, 'bash-stderr')
                    cmd, bare = pending['cmd'], unquote(pending['cmd'])
                    # What the owner typed is a command, not a search: `ssh m3 'sh … && git push'` is a push.
                    pushed = GIT_VERB_RE['push'].search(bare) or GIT_VERB_RE['push'].search(re.sub('["\']', ' ', cmd))
                    mt = TOKEN_RE.search(cmd)
                    shas = COMMIT_OK_RE.findall(out)
                    if mt:
                        ev['runs'].append(dict(pending, token='%s-%s' % mt.groups(), prep_epoch=int(mt.group(1)),
                                               result=classify_commit(out), void=void_reason(out), shas=shas,
                                               with_push=bool(pushed)))
                    elif GIT_VERB_RE['commit'].search(bare):
                        ev['typed'].append(dict(pending, result=classify_commit(out), shas=shas))
                    if pushed:
                        ev['pushes'].append(dict(pending, result=classify_push(out), after_line=bool(mt),
                                                 shas=push_shas(out)))
                    pending = None
                continue
            # `api-request-blob` and the like repeat old calls without a moment of their own: not events.
            if o.get('type') not in ('assistant', 'user') or ts is None or not isinstance(content, list):
                continue
            for x in content:
                if not isinstance(x, dict):
                    continue
                if x.get('type') == 'tool_use' and x.get('name') == 'Bash':
                    raw = (x.get('input') or {}).get('command', '')
                    cmd = unquote(raw)
                    what = set()
                    if any(not PREP_FLAG_RE.match(cmd, mp.end() - 1) for mp in PREP_CMD_RE.finditer(cmd)):
                        what.add('prep')
                    what.update(v for v in ('commit', 'push') if GIT_VERB_RE[v].search(cmd))
                    if 'prep' not in what and 'git-guard-prepare' in raw and not re.search(r'--(?:help|verify-last|check|pending)', raw):
                        what.add('maybe-prep')     # called through a variable or a quoted path: its output decides
                    if what:
                        calls[x.get('id')] = (what, sid, cwd, ts, raw)
                elif x.get('type') == 'tool_result' and x.get('tool_use_id') in calls:
                    cid = x['tool_use_id']
                    what, csid, ccwd, cts, raw = calls.pop(cid)
                    out = text_of(x.get('content'))
                    base = dict(id=cid, sid=csid, cwd=ccwd, ts=cts, sub=sub,
                                dirs=[d.strip('"\'') for d in CD_RE.findall(raw)][-3:])
                    if 'git-guard: BLOCKED' in out and x.get('is_error'):
                        why = PUSH_WHY_RE.search(out)
                        ev['agent_git'].append(dict(base, kind='agent-push' if why else 'agent-commit', shas=[],
                                                    result='blocked', why=push_block_reason(why.group(1)) if why else None))
                        continue
                    if 'maybe-prep' in what and (SELF_RE.search(out) or re.search(
                            r'^(?:git-guard-prepare: |# short call: )', out, re.M)) and read_prep(out)['outcome'] != 'unread':
                        what.add('prep')
                    if 'prep' in what:
                        ev['preps'].append(dict(base, cmd=raw, **read_prep(out)))
                    elif 'commit' in what:
                        shas = COMMIT_OK_RE.findall(out)
                        ev['agent_git'].append(dict(base, kind='agent-commit', shas=shas,
                                                    result='ok' if shas else 'no-commit-seen'))
                    if 'push' in what:
                        ev['agent_git'].append(dict(base, kind='agent-push', result=classify_push(out),
                                                    shas=push_shas(out)))
    return ev, {'%s\t%s' % k: sorted(v) for k, v in activity.items() if k[0] and k[1]}


def read_prep(out):
    """What one call of the helper came to: self-commit, line, self-failed, refused, backgrounded, unread."""
    shas = SELF_RE.findall(out)
    if not shas and 'committing now' in out:   # the outcome line cut off by the reader, git's own is there
        shas = COMMIT_OK_RE.findall(out)
    r = dict(shas=shas, token=None, refusal=None, config='changes vdm-plugins.json' in out
             or 'this commit changes `git-guard.assistant`' in out,
             mismatch=bool(shas) and ('does not match what was prepared' in out or 'it is not what was prepared' in out),
             long_subject="over this project's ceiling" in out)
    ms = SHORT_CALL_RE.search(out) or re.search(r'-commit-(\d{10})-(\d+)\.txt', out)
    if shas:
        r['outcome'] = 'self-commit'
    elif re.search(r'✗ nothing committed|nothing committed \(exit', out):
        r.update(outcome='self-failed', refusal=classify_commit(out))
    elif '✗ refused, nothing committed by this call' in out or prep_refusal(out) in HARD_REFUSALS:
        r.update(outcome='refused', refusal=prep_refusal(out))
    elif ms:
        r.update(outcome='line', token='%s-%s' % ms.groups())
    elif 'running in background' in out or 'committing now' in out:
        r['outcome'] = 'backgrounded'
    elif prep_refusal(out) != 'other':
        r.update(outcome='refused', refusal=prep_refusal(out))
    else:
        r['outcome'] = 'unread'
    return r


# Texts the helper prints only when it prepares nothing; the others it also prints as a warning above a line.
HARD_REFUSALS = ('subject-over-ceiling', 'a-line-still-waiting', 'nothing-staged', 'tree-differs-from-index',
                 'own-commit-running', 'no-path-list-under-grant', 'sync-not-caught-up',
                 'sync-conflict-copy-beside', 'replacement-character')


def kept_days():
    """How long the harness keeps a transcript: `cleanupPeriodDays`, 30 by default."""
    try:
        return int(json.load(open(os.path.expanduser('~/.claude/settings.json'))).get('cleanupPeriodDays', 30))
    except (OSError, ValueError, TypeError):
        return 30


def scan_transcripts(root, since, jobs):
    files = [f for f in glob.glob(os.path.join(root, '**', '*.jsonl'), recursive=True)]
    mtimes = {f: os.path.getmtime(f) for f in files}
    # Older files were deleted: before that the record is not complete. A few outlive the clean-up, so the
    # oldest file left is not the boundary (2026-12-24: three of 02.12, while the sessions of 03.12 were gone).
    since = max(since, min(mtimes.values()), time.time() - kept_days() * 86400) if files else since
    files = [f for f in files if mtimes[f] >= since]
    tr = {k: [] for k in KINDS}
    activity = collections.defaultdict(set)
    files.sort(key=os.path.getsize, reverse=True)
    with concurrent.futures.ProcessPoolExecutor(jobs) as ex:
        for ev, act in ex.map(scan_file, [(f, since) for f in files], chunksize=4):
            for k in KINDS:
                tr[k].extend(ev[k])
            for key, mins in act.items():
                activity[key].update(mins)
    copies = merge_events(tr, {k: [] for k in KINDS})
    tr.update(files=len(files), activity=activity, since=since, copies=copies)
    return tr


def merge_events(tr, other):
    """Each event once: a resumed conversation and the second machine both carry copies."""
    dropped = 0
    for k in KINDS:
        seen, kept = set(), []
        for r in tr[k] + other[k]:
            key = event_key(k, r)
            if key in seen:
                dropped += 1
                continue
            seen.add(key)
            kept.append(r)
        tr[k] = kept
    return dropped


def event_key(kind, r):
    return (kind, r['id'], r.get('kind')) if r.get('id') else (kind, r.get('ts'), r.get('cmd'))


def scan_state(state_dir, since):
    gone = collections.Counter()
    waiting = []
    for f in glob.glob(os.path.join(state_dir, '**', '*-commit-*.gone'), recursive=True):
        if os.path.getmtime(f) < since:
            continue
        try:
            line = open(f, encoding='utf-8', errors='replace').read()
        except OSError:
            continue
        gone[void_reason(line) or 'other'] += 1
    for f in glob.glob(os.path.join(state_dir, '**', '*-commit-*.txt'), recursive=True):
        mt = re.search(r'-commit-(\d{10})-(\d+)\.txt$', f)
        if mt and int(mt.group(1)) >= since:
            waiting.append('%s-%s' % mt.groups())
    return gone, waiting


def git(top, *args):
    try:
        r = subprocess.run(['git', '-C', top] + list(args), capture_output=True, text=True, timeout=30)
        return r.stdout if r.returncode == 0 else ''
    except Exception:
        return ''


def grant_of(top):
    for d in ('.claude', '.qwen'):
        try:
            v = json.loads(git(top, 'show', 'HEAD:%s/vdm-plugins.json' % d) or '{}').get('git-guard', {}).get('assistant')
        except (ValueError, AttributeError):
            v = None
        if v:
            return sorted([v] if isinstance(v, str) else v)
    return []


def coverage(top, since, owner, by, prepared):
    """The owner-named commits of the current branch in the window, by who made them according to the transcripts.

    `by-subject`: no output with the sha was seen (a pre-commit gone to the background, a reader that cut the
    output), but a call of the helper in `prepared` carries the commit's subject word for word."""
    c, rest = collections.Counter(), []
    for l in git(top, 'log', '--no-merges', '--since=@%d' % since, '--format=%h%x09%ae%x09%an%x09%s').splitlines():
        sha, mail, name, subject = l.split('\t', 3)
        if mail.lower() in owner or name.lower() in owner:
            who = by.get(sha[:7]) or ('by-subject' if len(subject) > 9 and subject in prepared else 'not-found')
            c[who] += 1
            if who == 'not-found':
                rest.append(sha[:7])
    return dict(c), rest


def repo_features(top, since, hosts, owner):
    feat = dict(exists=os.path.isdir(os.path.join(top, '.git')) or os.path.isfile(os.path.join(top, '.git')))
    if not feat['exists']:
        return feat
    feat['ci'] = any(os.path.exists(os.path.join(top, p)) for p in
                     ('.gitlab-ci.yml', '.github/workflows', '.woodpecker.yml', '.woodpecker', 'Jenkinsfile',
                      '.circleci', 'bitbucket-pipelines.yml'))
    url = git(top, 'remote', 'get-url', 'origin').strip()
    host = None
    if url:
        m = re.match(r'^(?:[a-z+]+://)?(?:[^@/]+@)?([^:/]+)', url)
        host = m.group(1) if m else url
    if host:
        if host not in hosts:
            hosts[host] = 'H%d' % (len(hosts) + 1)
        feat['remote'] = hosts[host]
    else:
        feat['remote'] = None
    log = git(top, 'log', '--since=@%d' % since, '--format=%H%x09%ae%x09%ad%x09%P%x09%an', '--date=short')
    rows = [l.split('\t') for l in log.splitlines() if l.count('\t') == 4]
    feat['others'] = len({r[1].lower() for r in rows if r[1].lower() not in owner and r[4].lower() not in owner})
    feat['grant'] = grant_of(top)
    feat['commits'] = len(rows)
    feat['merges'] = sum(1 for r in rows if len(r[3].split()) > 1)
    feat['authors'] = len({r[1] for r in rows})
    per_day = collections.Counter(r[2] for r in rows)
    feat['active_days'] = len(per_day)
    feat['median_per_active_day'] = statistics.median(per_day.values()) if per_day else 0
    feat['max_per_day'] = max(per_day.values()) if per_day else 0
    branch = git(top, 'rev-parse', '--abbrev-ref', 'HEAD').strip()
    default = git(top, 'symbolic-ref', '--short', 'refs/remotes/origin/HEAD').strip().split('/')[-1]
    feat['on_default_branch'] = (branch == default) if default else None
    feat['remote_branches'] = len([l for l in git(top, 'branch', '-r').splitlines() if '->' not in l])
    feat['hooks_path'] = bool(git(top, 'config', 'core.hooksPath').strip())
    names = set()
    for dirpath, dirnames, _ in os.walk(top):
        depth = dirpath[len(top):].count(os.sep)
        dirnames[:] = [d for d in dirnames if not d.startswith('.') and d != 'node_modules'] if depth < 2 else []
        names.update(d.lower() for d in dirnames)
    feat['correspondence_dirs'] = sorted(names & {'meetings', 'comms', 'people', 'letters', 'mail'})
    return feat


def pct(values, q):
    if not values:
        return None
    v = sorted(values)
    k = (len(v) - 1) * q
    lo = int(k)
    hi = min(lo + 1, len(v) - 1)
    return round(v[lo] + (v[hi] - v[lo]) * (k - lo), 1)


def overlap_share(activity_by_sid, minutes):
    """Share of `minutes` (prep moments) at which another session of the same tree was active within ±10 min."""
    if not minutes:
        return None
    hits = 0
    for sid, minute in minutes:
        found = False
        for other, mins in activity_by_sid.items():
            if other == sid:
                continue
            if any((minute + d) in mins for d in range(-10, 11)):
                found = True
                break
        hits += found
    return round(hits / len(minutes), 2)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--days', type=int, default=30)
    ap.add_argument('--transcripts', default=os.path.expanduser('~/.claude/projects'))
    ap.add_argument('--state', default=os.path.join(
        os.environ.get('XDG_STATE_HOME', os.path.expanduser('~/.local/state')), 'vdm-git'))
    ap.add_argument('--jobs', type=int, default=4, help='processes reading the transcripts')
    ap.add_argument('--names', action='store_true', help='print the P/H mapping to stderr (never commit it)')
    ap.add_argument('--dump-events', metavar='FILE',
                    help='write the raw events of this machine (session ids, project paths) and stop')
    ap.add_argument('--merge-events', metavar='FILE', nargs='*', default=[],
                    help='events dumped on another machine; duplicates (synced transcripts) dropped')
    a = ap.parse_args()
    t0 = time.time()
    asked = t0 - a.days * 86400
    tr = scan_transcripts(os.path.realpath(a.transcripts), asked, a.jobs)
    gone, waiting = scan_state(a.state, asked)
    if a.dump_events:
        ev = {k: tr[k] for k in KINDS}
        ev['activity'] = {k: sorted(m) for k, m in tr['activity'].items()}
        ev.update(files=tr['files'], gone=dict(gone), waiting=waiting, since=tr['since'])
        with (sys.stdout if a.dump_events == '-' else os.fdopen(os.open(a.dump_events, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), 'w')) as fh:
            json.dump(ev, fh)
        print('events: %s (%d s)' % (a.dump_events, time.time() - t0), file=sys.stderr)
        return
    merged = []
    for f in a.merge_events:
        ev = json.load(open(f))
        here = {k: len(tr[k]) for k in KINDS}
        merge_events(tr, ev)
        merged.append({k: dict(here=here[k], there=len(ev[k]), only_there=len(tr[k]) - here[k]) for k in KINDS})
        for k, mins in ev['activity'].items():
            tr['activity'][k].update(mins)
        tr['since'] = max(tr['since'], ev['since'])
        gone.update(ev['gone'])
        waiting.extend(ev['waiting'])
    since, end = tr['since'], t0
    days = (end - since) / 86400

    top = Toplevel()
    activity = collections.defaultdict(lambda: collections.defaultdict(set))
    for k, mins in tr['activity'].items():
        cwd, sid = k.split('\t')
        activity[top(cwd)][sid].update(mins)
    owner, sha_home = set(), {}
    for p in list(activity):
        if os.path.isdir(p):
            owner.update(x.lower() for x in (git(p, 'config', 'user.email').strip(), git(p, 'config', 'user.name').strip()) if x)
            for h in git(p, 'log', '--all', '--reflog', '--since=@%d' % (since - 5 * 86400), '--format=%H').splitlines():
                sha_home.setdefault(h[:7], p)

    def home(r):
        for x in r.get('shas') or ():
            if x[:7] in sha_home:
                return sha_home[x[:7]]
        for d in reversed(r.get('dirs') or [d.strip('"\'') for d in CD_RE.findall(r.get('cmd', ''))]):
            d = os.path.join(r['cwd'] or '/', os.path.expanduser(d))
            if os.path.isdir(d):
                return top(d)
        return top(r['cwd'])
    by = {}
    selfs = []
    for k, who in (('typed', 'owner-typed'), ('runs', 'owner-line'), ('agent_git', 'assistant-direct'), ('preps', 'assistant-prep')):
        for r in tr[k]:
            r['project'] = home(r)
            if r.get('kind') != 'agent-push':
                by.update((x[:7], who) for x in r['shas'])
    for r in tr['preps']:
        selfs.extend(dict(r, project=sha_home.get(x[:7], r['project']), sha=x[:7], known=x[:7] in sha_home) for x in r['shas'])
    selfs = list({r['sha']: r for r in selfs}.values())
    for r in tr['pushes']:
        r['project'] = home(r)

    projects = {r['project'] for k in KINDS for r in tr[k] if r.get('project')}
    prepared = '\n'.join(r['cmd'] for r in tr['preps'])
    ranked = sorted(projects, key=lambda p: (-sum(1 for k in KINDS for r in tr[k] if r['project'] == p), p))
    label = {p: 'P%d' % (i + 1) for i, p in enumerate(ranked)}
    hosts, out_projects, lost = {}, [], {}
    count = lambda rows, key='result': dict(collections.Counter(r[key] for r in rows if r.get(key)))

    def summary(sel):
        rs, pr, ag, pu, ty, se = (sel(x) for x in (tr['runs'], tr['preps'], tr['agent_git'], tr['pushes'], tr['typed'], selfs))
        waits = [(r['ts'] - r['prep_epoch']) / 60 for r in rs if r['result'] == 'ok' and r['ts'] >= r['prep_epoch']]
        pushes = [r for r in ag if r['kind'] == 'agent-push']
        return dict(
            owner_pastes=len(rs) + len(pu) + len(ty),
            owner_paste_days=dict(sorted(collections.Counter(
                time.strftime('%m-%d', time.localtime(r['ts'])) for r in rs + pu + ty).items())),
            line_runs=count(rs), void_reasons=count(rs, 'void'), typed_commits=count(ty), pushes=count(pu),
            wait_minutes=dict(n=len(waits), median=pct(waits, .5), p75=pct(waits, .75), max=pct(waits, 1)),
            prep_calls=count(pr, 'outcome'), prep_refusals=count(pr, 'refusal'),
            config_lines=len([r for r in pr if r['config']]),
            self_commits=len(se), self_commits_mismatch=len([r for r in se if r['mismatch']]),
            self_commits_sha_unknown=len([r for r in se if not r['known']]),
            agent_commits=count([r for r in ag if r['kind'] == 'agent-commit']),
            agent_pushes=count(pushes), push_blocked_why=count(pushes, 'why'))
    for p in ranked:
        here = lambda rows: [r for r in rows if r['project'] == p]
        feat = repo_features(p, since, hosts, owner)
        cov, lost[p] = coverage(p, since, owner, by, prepared) if feat['exists'] else ({}, [])
        minutes = [(r['sid'], int(r['ts'] // 60)) for r in here(tr['preps']) if r['ts'] and r['outcome'] in ('line', 'self-commit')]
        out_projects.append(dict(project=label[p], features=feat, sessions=len(activity.get(p, {})), coverage=cov,
                                 prep_with_other_session_within_10min=overlap_share(activity.get(p, {}), minutes),
                                 **summary(here)))
    report = dict(
        machines=1 + len(a.merge_events), merged=merged, copies_dropped_here=tr['copies'],
        window_asked=a.days, window_days=round(days, 1),
        window_from=dt.datetime.fromtimestamp(since).astimezone().isoformat(timespec='minutes'),
        generated=dt.datetime.now().astimezone().isoformat(timespec='minutes'),
        transcripts_scanned=tr['files'], sessions_with_records=len({s for d in activity.values() for s in d}),
        totals=dict(summary(lambda rows: rows), state_gone=dict(gone), state_waiting=len(waiting)),
        projects=out_projects, seconds=round(time.time() - t0))
    json.dump(report, sys.stdout, ensure_ascii=False, indent=1)
    print()
    if a.names:
        for p in ranked:
            print('%s\t%s\tnot found: %s' % (label[p], p, ' '.join(lost[p][:400])), file=sys.stderr)
        for h, l in hosts.items():
            print('%s\t%s' % (l, h), file=sys.stderr)


if __name__ == '__main__':
    main()
