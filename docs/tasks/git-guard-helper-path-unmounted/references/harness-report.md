# Draft report to the harness: a plugin's `bin/` is missing from the Bash tool's PATH in some sessions

Not sent. Whether to send it, and where, is the owner's decision.

---

**Title:** Plugin `bin/` directory intermittently missing from the Bash tool's PATH

**What happens.** A plugin ships an executable in `bin/`. In most sessions the Bash tool finds it by name. In some, the
first call answers `command not found`, while the same plugin's hooks and skills are loaded and work. Within one session
the state does not repair itself. No `bin/` of any plugin was on PATH in the one session where PATH was dumped.

**How often.** Eight sessions on one macOS machine between 2026-11-01 and 2026-12-24 (Claude Code 2.1.312, 2.1.337 and
2.1.358 among them). Other sessions of the same hours, same version, find the executable.

| Session | Started or resumed | Plugin updated | First failure |
|---|---|---|---|
| 1 | 2026-11-01 19:30:52Z | 19:41:43Z, during the session | 19:54:34Z |
| 2 | 2026-11-08 20:19:35Z | 21:48:37Z, during the session | 21:59:53Z |
| 3 | 2026-11-08 21:27:30Z | 21:48:37Z, during the session | 00:13:03Z |
| 4 | 2026-11-09 16:57:32Z, `--resume` | 2026-11-08, before the start | 2026-11-10 17:07:27Z |
| 5 | 2026-11-23 14:25:11Z | 14:26:06Z, during the session | 14:35:43Z |
| 6 | 2026-12-07 15:08:23Z | 2026-12-02, before the start | 15:19:45Z |
| 7 | 2026-12-17 19:41:22Z | 2026-12-02, before the start | 19:47:20Z |
| 8 | 2026-12-24 22:01:16Z | 22:11Z and 22:44Z, during the session | 22:51:13Z |

**What it is not.** Not an update during the session alone: sessions 4, 6 and 7 started days after the last one. Not
`--resume` alone: session 2 was started afresh. In the case checked (4), nothing in the project rewrites PATH.

**Expected.** `bin/` of every enabled plugin on the Bash tool's PATH in every session, or a documented way for a hook to
learn that it is not there.

**Workaround in the plugin.** Its hooks name the executable by the absolute path of their own version.
