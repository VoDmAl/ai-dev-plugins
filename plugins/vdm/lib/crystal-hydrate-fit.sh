#!/bin/bash
# crystal-hydrate-fit.sh — lays the session-start text of the crystals out so that the
# harness delivers it whole. Sourced by crystal-hydrate.sh; vdm only.
#
# The harness puts a hook's text longer than about 10 000 characters into a file and
# hands the session its first 2 KB. Measured on one machine's transcripts, two weeks to
# 2026-12-25: the longest text that arrived whole was 9 613 characters (13 079 bytes),
# the shortest put away 10 145. The unit is the UTF-16 one a JavaScript string counts,
# and the text is `additionalContext`, not the JSON around it. In a week 617 of 766
# starts lost everything below the preview: dates past due, letters nobody closed.
#
# Three layouts, the first that fits:
#   1. within PREVIEW: as it always was, the list first. All of it is in any preview.
#   2. within MAX: every line whole, signals first, the list of crystals after them.
#   3. over MAX: items shortened, then left out, by the shares below. The second line
#      says so, counts every category and names the command that prints it all.
#
# Order of 2 and 3 is by what a loss costs: conflict copies (a version of the file
# lost), waits nobody watches (those past due or with a dead letter first), waits whose
# letter was not checked, dates that came, crystals out of work past due, where to start
# on each, the list, notes without a commit, waits a letter ahead will check anyway.
#
# Input, a record a line, fields split by \037 (the callers strip it from a file's text):
#   head <text>                        a header line
#   list <slug> <counts> <read> <regular 0|1> <overdue>       one root
#   group <root> <item> <overdue>      several roots
#   copies <path>
#   waits|unchecked|ahead <dead 0|1> <prefix> <item>
#   alarms <text>
#   parked <item>
#   start block|item|wait <last-updated> <slug> <step>       (lib/crystal-hydrate-start.sh)
#   notes <text> <short text>
#   foot <text>
#
# @see docs/tasks/session-start-hook-budget/workitem.md — DL #2–#5

# Characters, UTF-16. MAX leaves the harness's threshold a thousand of room.
CRYSTAL_START_MAX=9000
CRYSTAL_START_PREVIEW=2000
# What each category is sure of in layout 3, its heading included. What one leaves
# unused goes to the list first — a crystal not named takes its waits with it — and then
# down the order. The shares and the fixed lines (header, notice, footer: under 900)
# take all of MAX: a new category takes its share from these.
CRYSTAL_START_SHARES="copies=700 waits=2400 unchecked=400 alarms=800 parked=300 start=1100 list=1500 notes=400 ahead=500"
# A step in the start text is one line, the rest of it is in the file
# (crystal-entry-point, DL #7): its length, and the length in layout 3.
CRYSTAL_START_STEP="200 120"

# crystal_start_fit <command that prints all> <directory of the crystals> [full]
# Records on stdin, the text on stdout. `full`: layout 2 whatever its length.
# LC_ALL=C: one meaning of length() in every awk — bytes, counted into characters here.
crystal_start_fit() {
  CMD="$1" DIR="$2" FULL="${3:-}" TODAY="$(_vdm_today)" SHARES="$CRYSTAL_START_SHARES" STEP="$CRYSTAL_START_STEP" \
  LC_ALL=C awk -F '\037' -v max="$CRYSTAL_START_MAX" -v preview="$CRYSTAL_START_PREVIEW" '
    # Characters as the harness counts them.
    function u(s,   lead4) {
      lead4 = gsub(/[\360-\367]/, "&", s); gsub(/[\200-\277]/, "", s)
      return length(s) + lead4
    }
    # The first characters of s, n at most with the mark: whole ones, back to a word
    # when it is near.
    function cut(s, n,   k, c, t) {
      if (n < 3) n = 3
      k = 0
      while ((c = n - 2 - u(substr(s, 1, k))) > 0 && k < length(s)) k += c
      while (substr(s, k + 1, 1) ~ /[\200-\277]/) k++
      if (k >= length(s)) return s
      t = substr(s, 1, k)
      if (substr(s, k + 1, 1) != " " && match(t, / [^ ]*$/) && RSTART > k * 0.7) t = substr(t, 1, RSTART - 1)
      sub(/[ ,;:.(]+$/, "", t)
      return t "…"
    }
    function due_of(s) { return match(s, /'"$_VDM_DUE_RE"'/) ? substr(s, RSTART, RLENGTH) : "" }
    # An item too long for n characters, in n: its condition and its date stay; its
    # history goes first, then its `check:`, then the end of its text. Whatever is gone
    # leaves a `…`.
    function clip(s, n,   p, head, cond, rest, due, ud, room, out) {
      due = due_of(s); ud = (due == "") ? 0 : u(due) + 1; rest = ""
      if (!match(s, /(^|[ (\[])when:/)) out = cut(s, n - ud - (ud ? 2 : 0))
      else {
        p = RSTART + RLENGTH - 5
        head = substr(s, 1, p - 1); cond = substr(s, p)
        if (match(cond, /[ ;,.(]+(check|letter):/)) { rest = substr(cond, RSTART); cond = substr(cond, 1, RSTART - 1) }
        if (u(cond) > int(n * 0.6)) { cond = cut(cond, int(n * 0.6)); rest = "" }
        room = n - u(cond) - ud - 3
        if (u(head) > room) { head = cut(head, room) " "; rest = "" }
        out = head cond
        room = n - u(out) - ud - 2
        if (rest != "" && room > 40) out = out cut(rest, room)
      }
      if (due != "" && !index(out, due)) out = out " " due
      return (out ~ /…$/) ? out : out " …"
    }
    # What is lost first is what nobody will bring back: a dead letter, then the date
    # that passed last, then the nearest date ahead, then the rest as they stand.
    function rank(dead, item,   d, iso) {
      if (dead) return "0"
      d = due_of(item); gsub(/[^0-9]/, "", d)
      if (d == "") return "3"
      iso = substr(d, 1, 4) "-" substr(d, 5, 2) "-" substr(d, 7, 2)
      return (iso < today) ? "1" (99999999 - d) : "2" d
    }
    # An item: what stands before its text, the text, and the text of a cut start.
    function add(sec, pre, whole, short, key,   i) {
      i = ++n[sec]; O[sec, i] = i
      P[sec, i] = pre; UP[sec, i] = u(pre); K[sec, i] = key
      W[sec, i] = whole; UW[sec, i] = u(whole)
      S[sec, i] = short; US[sec, i] = (short == whole) ? UW[sec, i] : u(short)
      return i
    }
    # O[sec, 1…]: the items by key, equal ones as they came. A merge sort: a pass over
    # them all per doubling.
    function order(sec,   w, i, j, a, b, ae, be, m) {
      m = n[sec]
      for (w = 1; w < m; w *= 2) {
        for (i = 1; i <= m; i += 2 * w) {
          a = i; ae = (i + w <= m + 1) ? i + w : m + 1; b = ae; be = (ae + w <= m + 1) ? ae + w : m + 1
          for (j = i; j < be; j++) {
            if (b >= be || (a < ae && K[sec, O[sec, a]] <= K[sec, O[sec, b]])) TMP[j] = O[sec, a++]
            else TMP[j] = O[sec, b++]
          }
        }
        for (i = 1; i <= m; i++) O[sec, i] = TMP[i]
      }
    }
    function heading(sec, tier) { return (sec == "list" && tier) ? HL : H[sec] }
    # What stands between an item and the one before it.
    function joint(sec, i, last) {
      if (sec == "parked") return last ? ", " : ""
      if ((sec, i) in G) return (last && G[sec, i] == G[sec, last]) ? ", " : "\n  - " G[sec, i] ": "
      return "\n"
    }
    # The most an item takes at a tier: 0 whole, else its short text in that many characters.
    function width(sec, i, tier) {
      if (!tier) return UP[sec, i] + UW[sec, i]
      return UP[sec, i] + ((sec in LATE) && US[sec, i] > tier ? tier : US[sec, i])
    }
    # The size of a category with every item in, the blank line before it included.
    function need(sec, tier,   i, s, last) {
      if (!n[sec]) return 0
      s = 2 + u(heading(sec, tier)) + (sec == "parked" ? u(PARKED_END) : 0)
      for (i = 1; i <= n[sec]; i++) { s += u(joint(sec, O[sec, i], last)) + width(sec, O[sec, i], tier); last = O[sec, i] }
      return s
    }
    # Prints a category in room characters; what does not fit is counted. As read, not
    # by key, when asread.
    function lay(sec, room, tier, asread,   h, i, k, j, t, w, used, last, left1, late1) {
      h = heading(sec, tier); printf "%s", (h == "" ? "" : h)
      used = 2 + u(h) + (sec == "parked" ? u(PARKED_END) : 0)
      for (k = 1; k <= n[sec]; k++) {
        i = asread ? k : O[sec, k]
        j = joint(sec, i, last); w = u(j) + width(sec, i, tier)
        if (used + w > room) { left1++; if (K[sec, i] ~ /^[01]/) late1++; continue }
        t = tier ? S[sec, i] : W[sec, i]
        if (tier && (sec in LATE) && US[sec, i] > tier) t = clip(t, tier)
        # The first line of a category without a heading opens no line of its own.
        if (h == "" && !last && substr(j, 1, 1) == "\n") j = substr(j, 2)
        printf "%s%s%s", j, P[sec, i], t
        last = i; used += w
      }
      if (sec == "parked") printf "%s%s", (left1 ? (last ? ", " : "") "+" left1 " more" : ""), PARKED_END
      else if (left1) printf "\n  … +%d more%s", left1, ((late1 && (sec in LATE)) ? ", " late1 " of them past due" (sec == "waits" ? " or with a dead letter" : "") : "")
    }
    # The crystals whose word it is first, then the freshest.
    function start_key(kind, upd,   d) {
      d = upd; gsub(/[^0-9]/, "", d)
      return (kind == "block" ? 0 : kind == "item" ? 1 : 2) sprintf("%08d", 99999999 - d)
    }
    function say(k, what) { return k ? (said++ ? ", " : "") k " " what : "" }

    BEGIN {
      today = ENVIRON["TODAY"]; full = (ENVIRON["FULL"] != "")
      split(ENVIRON["STEP"], STEP, " ")
      ns = split("copies waits unchecked alarms parked start list notes ahead", ORD, " ")
      no = split("list start waits ahead unchecked copies parked alarms notes", OLD, " ")
      m = split(ENVIRON["SHARES"], q, " ")
      for (i = 1; i <= m; i++) { split(q[i], kv, "="); SHARE[kv[1]] = kv[2] + 0 }
      # The categories whose items may be shortened, and how many of each are past due.
      LATE["waits"] = LATE["unchecked"] = LATE["ahead"] = 0
      H["waits"] = "Waiting for an event — nothing watches it. Check the event first, before the step behind it:"
      H["ahead"] = "Waiting for an event — a letter to this project checks it at the time named:"
      H["unchecked"] = "Waiting for an event — the letter each one names was NOT checked, the intercom store did not open. Look at the letter first:"
      H["copies"] = "⚠ A Syncthing conflict copy lies beside an active workitem: two machines edited it, and what one of them wrote may be only in the copy. Bring the two and HEAD together before you edit it, and delete the copy only then; look at `git log` and the other sessions first, one may be at it:"
      H["alarms"] = "⏰ Put off to a date, and the date has come; each line stays until the date or the status changes:"
      H["parked"] = "⏰ Not in work, with promises past due — a pause does not move a date: "
      H["start"] = "Where to start, the first step only (`▶` as the crystal says, `▷` its first open item that waits for no event):"
      PARKED_END = ". /vdm:crystal-cave shows the dates."
    }
    { sec = $1 }
    sec == "head" { header = header (header == "" ? "" : "\n") $2 }
    sec == "foot" { footer = footer (footer == "" ? "" : "\n") $2 }
    sec == "list" {
      if (!$5) irregular = 1
      t = "  - " $2 ": " $3
      add(sec, "", t "  (Read " $4 ")", t ($5 ? "" : "  (Read " $4 ")"), $6 > 0 ? "0" : "1")
    }
    sec == "group" { i = add("list", "", $3, $3, "0"); G["list", i] = $2 }
    sec == "copies" { add(sec, "", "  - " $2, "  - " $2, "0") }
    sec in LATE { t = rank($2, $4); if (t ~ /^[01]/) LATE[sec]++; add(sec, $3, $4, $4, t) }
    sec == "alarms" { add(sec, "", $2, (length($2) > 300 ? cut($2, 300) : $2), "0") }
    sec == "parked" { add(sec, "", $2, $2, "0") }
    sec == "start" {
      t = ($2 == "wait") ? "no step to begin now, every open item waits for an event" : $5
      add(sec, "  " ($2 == "block" ? "▶ " : "▷ ") $4 ": ", (full || u(t) <= STEP[1]) ? t : cut(t, STEP[1]), u(t) <= STEP[2] ? t : cut(t, STEP[2]), start_key($2, $3))
    }
    sec == "notes" { add(sec, "", $2, $3, "0") }
    END {
      # The crystals keep their order while all of them are whole.
      for (i = 1; i <= ns; i++) if (ORD[i] != "list" && ORD[i] != "start") order(ORD[i])
      fixed = u(header) + (footer == "" ? 0 : u(footer) + 2)
      sum = fixed; for (i = 1; i <= ns; i++) sum += need(ORD[i], 0)
      for (i = 1; i <= ns; i++) ROOM[ORD[i]] = 1e12

      # 1. As it always was, when that is within a preview.
      if (!full && sum <= preview) {
        printf "%s", header; some = (header != "")
        for (i = 1; i <= no; i++) if (n[OLD[i]]) {
          s = OLD[i]
          printf "%s", (!some ? "" : (s == "list" ? "\n" : "\n\n")); lay(s, 1e12, 0, 1); some = 1
        }
        printf "%s%s", (footer != "" && some ? "\n\n" : ""), footer
        exit
      }

      # 2. and 3. The signals first; the list gets a heading of its own.
      sub(/:$/, ".", header)
      H["list"] = "Active workitems:"
      HL = "Active workitems"
      if (!(("list", 1) in G)) HL = HL ", each `" ENVIRON["DIR"] "/<slug>/workitem.md`" (irregular ? " unless its line says otherwise" : "")
      HL = HL ":"
      sum += n["list"] ? u(H["list"]) : 0
      tier = 0
      if (!full && sum > max) {
        notice = say(n["list"], "active") say(n["copies"], "conflict copies")
        notice = notice say(n["waits"], "waiting with nothing watching" (LATE["waits"] ? " (" LATE["waits"] " past due or with a dead letter)" : ""))
        notice = notice say(n["unchecked"], "waiting, letter not checked") say(n["alarms"], "put off to a date that came")
        notice = notice say(n["parked"], "out of work past due") say(n["ahead"], "waiting under a letter")
        notice = "✂ Cut to what a session start delivers whole: `…` ends a shortened item, `+N more` counts those left out. In all: " notice ". Every line, whole: " ENVIRON["CMD"]
        fixed += u(notice) + 1
        # The crystals with a date past due lead the list: not all of it may fit.
        order("list"); order("start")
        nt = split("600 400 280 200", T, " ")
        for (k = 1; k <= nt; k++) {
          tier = T[k]; sum = fixed
          for (i = 1; i <= ns; i++) sum += (ND[ORD[i]] = need(ORD[i], tier))
          if (sum <= max) break
        }
        if (sum > max) {
          left = max - fixed
          for (i = 1; i <= ns; i++) { s = ORD[i]; ROOM[s] = (ND[s] < SHARE[s]) ? ND[s] : SHARE[s]; left -= ROOM[s] }
          for (i = 0; i <= ns; i++) {
            s = i ? ORD[i] : "list"
            g = ND[s] - ROOM[s]; if (g > left) g = left
            if (g > 0) { ROOM[s] += g; left -= g }
          }
          # Room for the line that counts the rest, where not all of it fits.
          for (s in ROOM) if (ROOM[s] < ND[s]) ROOM[s] -= 70
        }
      }
      printf "%s", header; some = (header != "")
      if (notice != "") { printf "%s%s", (some ? "\n" : ""), notice; some = 1 }
      for (i = 1; i <= ns; i++) if (n[ORD[i]]) { printf "%s", (some ? "\n\n" : ""); lay(ORD[i], ROOM[ORD[i]], tier); some = 1 }
      if (footer != "") printf "%s%s", (some ? "\n\n" : ""), footer
    }
  '
}
