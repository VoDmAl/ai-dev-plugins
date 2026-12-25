# Draft report to the harness: a cut shell snapshot takes every plugin's `bin/` off the Bash tool's PATH

Not sent. Whether to send it, and where, is the owner's decision.

---

**Title:** Shell snapshot cut by its 10 s limit is still used: plugin `bin/` missing from the Bash tool's PATH (still in 2.1.358)

**This is #68066 again.** That issue (2026-06-12, closed 2026-07-25 as inactive, now locked) names the cause: plugin `bin/`
directories reach the Bash tool only through the last line of the session's shell snapshot, `export PATH=…`; the build of the
snapshot is stopped after 10 s; what was written by then stays in use for the whole session. We met it from the other end — a
plugin's helper that some sessions cannot find — and can add measurements.

**What happens.** In most sessions the Bash tool finds a plugin's executable by name. In some, the first call answers
`command not found`, while the same plugin's hooks and skills work. The session does not recover.

**Measured on one macOS machine, zsh:**

- Of the 22 snapshots on disk, 3 have no `export PATH` line. They end in the functions (84,081 bytes) or at the shell options
  (762,776 and 805,641); a complete one is 797,315–854,023.
- Two of the three carry the build's start time in their names. The last write came 9.87 s and 10.02 s after it.
- Sourcing each of the three in a clean shell: the helper is not found. Sourcing a complete one: found.
- One of them belongs to a session that failed. Its first Bash call was at 19:41:46.4Z, the build began at 19:41:47.7Z and
  stopped at 19:41:57.7Z, the call returned at 19:41:58.5Z, and at 19:47:20Z the helper was `command not found`.

**Reproduced on 2.1.358.** Two throwaway `claude -p` sessions, same PATH without plugin directories, one Bash call each,
`command -v <helper>`. With the usual login shell: the path of the helper. With `sleep 14` in the login profile: nothing.

**How often.** Eight sessions on that machine between 2026-11-01 and 2026-12-24 (2.1.312, 2.1.337 and 2.1.358 among them). Two of
them started within a minute or so of a cut snapshot's build; the snapshots of the other six are no longer on disk, so for those
the cause is not shown.

**The shell is not slow.** The same login shell with all its functions printed takes 0.6 s alone, 0.7 s with 8 at once and 2.7 s with
24 at once. The limit is passed only when many sessions start together on a busy machine.

**Expected.** Any one of these: a snapshot is used only when it is complete (written aside and renamed); an incomplete one is built
again; the plugins' `bin/` go into the environment of each Bash call instead of the snapshot.

**What we do meanwhile.** Our hook names the helper by its full path in every text that asks to run it.
