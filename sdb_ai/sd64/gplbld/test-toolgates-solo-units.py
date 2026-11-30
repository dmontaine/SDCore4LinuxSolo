#!/usr/bin/env python3
"""test-toolgates-solo-units.py - the gates page, TOOL.GATES (`gpl.bp/tool_gates`), as invariants read off the source (Solo carry 20b of Core's S.75 A2).  Free: no install, no sudo, no sd.

    python3 /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/test-toolgates-solo-units.py [--selftest]

Core has two pages under this name (the administrator's matrix of every registered account against every gate, test-toolgates-units.py, and the holder's read-only view, test-toolmygates-units.py);
Solo has one account and no modify.account, so it has ONE page with six rows (sh, os, net, ai, since 15 Nov 26 xfer, file transfer, and since 17 Nov 26 jobs, S.247) and two modes: it shows what the
session may do to every session, and turns a gate ON or off through the five verbs that own the gates (set.os.access, set.net.access, set.ai gate, set.xfer.access, set.jobs.access) for the administrator.
This file holds that page against the five verbs, keys.h and int$keys.h.

WHAT THIS IS, AND WHAT IT IS NOT.  It reads the page's BASIC as text, with comments removed.  ***IT RUNS NOTHING, SO IT CANNOT SAY THAT A GATE CHANGES***: that is `sandbox-tool-gates-solo.py`
(a private SD, plain and administrator sessions on pseudo-terminals, the register on the disk, the helper's own reading form and the audit file as the evidence).  What a text check is for: the
properties that make the page a FRONT END - it is open to every session but offers its keys to the administrator only, it reads the register for the administrator only, it asks and never tries, it
runs three commands through the one place that runs commands each only after the box was answered Run, it asks for the gate's name before turning a gate ON, it decides ON or off from the REGISTER
and not from the session, and its table of words is the verbs' own - which are mostly ORDER and ABSENCE, and an edit that moves one still compiles.

--selftest breaks each invariant in the way an edit plausibly would and requires a check to notice; a mutant that nothing catches is a failure of the self-test.
"""

import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SDSYS = os.path.normpath(os.path.join(HERE, "..", "sdsys"))
GPL = os.path.join(SDSYS, "gpl.bp")
FILES = {
    "page": os.path.join(GPL, "tool_gates"),
    "run": os.path.join(GPL, "tk_run"),
    "voc": os.path.join(SDSYS, "voc_template", "tool.gates"),
    "newvoc": os.path.join(SDSYS, "newvoc", "tool.gates"),
    "help": os.path.join(SDSYS, "helptext", "tool.gates.page"),
    "setos": os.path.join(GPL, "setosacc"),
    "setnet": os.path.join(GPL, "setnetacc"),
    "setai": os.path.join(GPL, "setai"),
    "setxfer": os.path.join(GPL, "setxferacc"),
    "setjobs": os.path.join(GPL, "setjobsacc"),
    "keys": os.path.join(SDSYS, "syscom", "keys.h"),
    "ikeys": os.path.join(GPL, "int$keys.h"),
}


def load():
    raw = {}
    for k, p in FILES.items():
        try:
            with open(p, encoding="latin-1") as f:
                raw[k] = f.read()
        except OSError:
            raw[k] = ""
    return raw


def strip_bas(src):
    out = []
    for line in src.split("\n"):
        s = line.lstrip()
        if s.startswith("*") or s.startswith("!"):
            out.append("")
            continue
        cut = line.find(";*")
        out.append(line if cut < 0 else line[:cut])
    return "\n".join(out)


def block(text, label):
    """The text of an internal subroutine: from its label to the next label at the start of a line (or to END)."""
    m = re.search(r"^" + re.escape(label) + r":\s*$", text, re.M)
    if not m:
        return ""
    n = re.search(r"^[a-z][a-z.0-9]*:\s*$|^end\s*$", text[m.end():], re.M)
    return text[m.start(): m.end() + (n.start() if n else len(text))]


def define(src, name):
    m = re.search(r"\$define\s+" + re.escape(name) + r"\s+(\d+)", src)
    return int(m.group(1)) if m else None


def checks(raw):
    rows = []

    def ck(i, what, ok, detail=""):
        rows.append((i, what, bool(ok), detail))

    pg = strip_bas(raw["page"])
    ck("GS0", "NULL CASE: the page, both VOC entries, the help record, the three verbs and the two key headers were found and are not empty (a check on nothing would pass)",
       len(pg) > 9000 and raw["voc"].strip() != "" and raw["newvoc"].strip() != "" and len(raw["help"].split("\n")) >= 4 and len(raw["run"]) > 500
       and all(len(raw[k]) > 500 for k in ("setos", "setnet", "setai", "keys", "ikeys")), "%d" % len(pg))
    ck("GS1", "the page is an internal program catalogued as $tool_gates, and both of Solo's VOC layers (voc_template and newvoc) have it as a verb for that program: the page is open to every session and "
       "decides by itself what to offer",
       re.search(r"^\$internal\s*\nprogram \$tool_gates\s*\n\$catalog \$tool_gates\b", pg, re.M) is not None and raw["voc"].split("\n")[:3] == ["V", "CA", "$tool_gates"]
       and raw["newvoc"].split("\n")[0][:1] == "V" and raw["newvoc"].split("\n")[1:3] == ["CA", "$tool_gates"],   # 14 Nov 26 S.234 N13: newvoc's field 1 carries a description, as Core's does
       repr((raw["voc"][:30], raw["newvoc"][:30])))
    i_open = pg.find("call $tk_open('tool.gates', '', ctx, err)")
    i_adm = pg.find("adm = (if kernel(K$ADMINISTRATOR, -1) then 1 else 0)")
    i_aud = pg.find("if adm then void kernel(K$AUDIT, 'tool start app=tool.gates')")
    i_read = pg.find("gosub read.all")
    ck("GS2", "it opens the toolkit's base for ANY session first (an audience of '', a refusal is shown and the program stops), asks who it is, writes the one audit line 'tool start' for the "
       "administrator only, and reads only after that; there is no other K$AUDIT in the page (the three verbs write their own)",
       0 < i_open < i_adm < i_aud < i_read and re.search(r"call \$tk_open\('tool\.gates', '', ctx, err\)\s*\n\s*if err # '' then\s*\n\s*display err\s*\n\s*stop\s*\n\s*end", pg) is not None
       and pg.count("K$AUDIT") == 1, "open %s adm %s audit %s read %s" % (i_open, i_adm, i_aud, i_read))
    ck("GS3", "it runs FIVE commands, set.os.access, set.net.access, set.ai, set.xfer.access and (17 Nov 26) set.jobs.access, through $tk_run and nowhere else: one allow list, ONE call of $tk_run, "
       "directly after the confirm box and guarded by res = 'run'; no execute, perform, chain, write, delete or sequential-file statement",
       re.findall(r"\ballow = '([^']*)'", pg) == ["set.os.access set.net.access set.ai set.xfer.access set.jobs.access"] and pg.count("call $tk_run(allow, sent, out, st, err)") == 1
       and len(re.findall(r"call \$tk_confirm\(sent, el, '', res, cmsg\)\s*\n\s*if res = 'run' then\s*\n\s*call \$tk_run\(allow, sent, out, st, err\)", pg)) == 1
       and not re.search(r"^\s*(?:execute|os\.execute|perform|chain|write[uv]?|delete[uv]?|matwrite[u]?|openseq|writeseq|deleteseq)\b", pg, re.M),
       "run %d" % pg.count("call $tk_run("))
    gi = re.search(r"gids = '([^']+)'((?: : @fm : '[^']+')+)", pg)
    ids = ([gi.group(1)] + re.findall(r"'([^']+)'", gi.group(2))) if gi else []
    con = re.search(r"gcmd\.on = ([^\n]+)", pg)
    cof = re.search(r"gcmd\.off = ([^\n]+)", pg)
    cons = re.findall(r"'([^']+)'", con.group(1)) if con else []
    cofs = re.findall(r"'([^']+)'", cof.group(1)) if cof else []
    ck("GS4", "the table has six gates in this order: sh, os, net, ai, xfer, jobs; each gate's ON and OFF sentence is the verb's own words: set.os.access sh|os on|off, set.net.access on|off, set.ai gate on|off, "
       "set.xfer.access on|off, set.jobs.access on|off",
       ids == ["sh", "os", "net", "ai", "xfer", "jobs"] and cons == ["set.os.access sh on", "set.os.access os on", "set.net.access on", "set.ai gate on", "set.xfer.access on", "set.jobs.access on"]
       and cofs == ["set.os.access sh off", "set.os.access os off", "set.net.access off", "set.ai gate off", "set.xfer.access off", "set.jobs.access off"] and "NG = 6" in pg, repr((ids, cons, cofs)))
    sj = strip_bas(raw["setjobs"])
    ck("GS4c", "17 Nov 26 (S.247): set.jobs.access asks for the administrator first, takes ON or OFF and nothing after, writes ONLY field 23 (ACC$JOBS, defined as 23 in keys.h), 'yes' or 'no', under a "
       "lock, and audits in lower case; the page reads the same field for every session",
       sj.find("if not(kernel(K$ADMINISTRATOR, -1)) then") >= 0 and sj.find("if not(kernel(K$ADMINISTRATOR, -1)) then") < sj.find("openpath")
       and "case upcase(word.1) = 'ON'  ; jb.want = @true" in sj and "case upcase(word.1) = 'OFF' ; jb.want = @false" in sj and "or word.2 # ''" in sj
       and "if jb.want then acc.new<ACC$JOBS> = 'yes' else acc.new<ACC$JOBS> = 'no'" in sj and "readu acc.rec from acc.f, acc.name else" in sj
       and len(re.findall(r"acc\.new<ACC\$[A-Z.]+>\s*=", sj)) == 2 and "'set.jobs.access ' : downcase(word.1) : ' account=' : acc.name" in sj
       and define(raw["keys"], "ACC$JOBS") == 23 and "gnow<6> = (if upcase(trim(xf.rec<ACC$JOBS>)) = 'YES' then 1 else 0)" in pg, repr(define(raw["keys"], "ACC$JOBS")))
    sx = strip_bas(raw["setxfer"])
    ck("GS4b", "15 Nov 26: set.xfer.access asks for the administrator first, takes ON or OFF and nothing after, writes ONLY field 22 (ACC$XFER, defined as 22 in keys.h), 'yes' or 'no', under a lock, and audits "
       "in lower case",
       sx.find("if not(kernel(K$ADMINISTRATOR, -1)) then") >= 0 and sx.find("if not(kernel(K$ADMINISTRATOR, -1)) then") < sx.find("openpath")
       and "case upcase(word.1) = 'ON'  ; xf.want = @true" in sx and "case upcase(word.1) = 'OFF' ; xf.want = @false" in sx and "or word.2 # ''" in sx
       and "if xf.want then acc.new<ACC$XFER> = 'yes' else acc.new<ACC$XFER> = 'no'" in sx and "readu acc.rec from acc.f, acc.name else" in sx
       and len(re.findall(r"acc\.new<ACC\$[A-Z.]+>\s*=", sx)) == 2 and "'set.xfer.access ' : downcase(word.1) : ' account=' : acc.name" in sx
       and define(raw["keys"], "ACC$XFER") == 22, repr(define(raw["keys"], "ACC$XFER")))
    so, sn, sa = strip_bas(raw["setos"]), strip_bas(raw["setnet"]), strip_bas(raw["setai"])
    ck("GS5", "those words are what the three verbs take, read off their sources: set.os.access takes SH or OS and ON or OFF in that order, set.net.access takes ON or OFF, set.ai takes GATE and on or off; "
       "each verb asks for the administrator by itself",
       "case upcase(word.1) = 'SH' ; os.field = ACC$SH" in so and "case upcase(word.1) = 'OS' ; os.field = ACC$OS.EXEC" in so and "upcase(word.2) = 'ON'" in so and "upcase(word.2) = 'OFF'" in so
       and "case upcase(word.1) = 'ON'" in sn and "case upcase(word.1) = 'OFF'" in sn and "sub = 'gate' and n.words = 3" in sa and "downcase(field(words, ' ', 3)) = 'on'" in sa
       and all("kernel(K$ADMINISTRATOR, -1)" in t or "K$ADMINISTRATOR" in t for t in (so, sn, sa)))
    ra = block(pg, "read.all")
    ck("GS6", "what the page reads is the register's fields 7, 8 and 15 (ACC$SH, ACC$OS.EXEC, ACC$NET - the fields the verbs write), the kernel's K$SH, K$OS.EXEC and K$NET with -1 (an ask, never a set), "
       "and the helper's status; the field numbers and the key numbers are the headers'",
       "acc.rec<ACC$SH>" in ra and "acc.rec<ACC$OS.EXEC>" in ra and "acc.rec<ACC$NET>" in ra and "kernel(K$SH, -1)" in ra and "kernel(K$OS.EXEC, -1)" in ra and "kernel(K$NET, -1)" in ra
       and "kernel(K$AI.STATUS, 0)" in ra and not re.search(r"kernel\(K\$(?:SH|OS\.EXEC|NET), [^-]", pg)
       and (define(raw["keys"], "ACC$SH"), define(raw["keys"], "ACC$OS.EXEC"), define(raw["keys"], "ACC$NET")) == (7, 8, 15)
       and (define(raw["ikeys"], "K$SH"), define(raw["ikeys"], "K$OS.EXEC"), define(raw["ikeys"], "K$NET")) == (93, 94, 127)
       and "acc.rec<ACC$SH>" in so and "acc.rec<ACC$OS.EXEC>" in so and "acc.rec<ACC$NET>" in sn,
       repr((define(raw["keys"], "ACC$SH"), define(raw["keys"], "ACC$OS.EXEC"), define(raw["keys"], "ACC$NET"), define(raw["ikeys"], "K$SH"), define(raw["ikeys"], "K$OS.EXEC"), define(raw["ikeys"], "K$NET"))))
    i_if = ra.find("         if adm then\n            reg.ok = 1")
    i_rd = ra.find("read acc.rec from acc.f, acc.name then")
    ck("GS7", "THE REGISTER'S OTHER STATES ARE THE ADMINISTRATOR'S ONLY: the register is opened ONCE, the one record of the one account (sduser) is read and the file closed; the three register states "
       "(gset 1-3, and reg.ok) are set only inside 'if adm then', so a session that is not the administrator gets null for them (a dash on the page).  15 Nov 26: the record is read for every session "
       "because file transfer has no session copy - RECEIVE, SEND and the server read field 22 each time - and a non-administrator takes ONLY that field from it (gnow<5>)",
       0 < i_rd < i_if and pg.count("openpath") == 1 and "acc.name = 'sduser'" in pg and "close acc.f" in ra and "reg.ok = 0" in ra
       and ra.find("reg.ok = 0") < i_if and re.search(r"gnow = '' ; gset = ''", ra) is not None and ra.count("gset<") >= 4
       and "gnow<5> = (if upcase(trim(xf.rec<ACC$XFER>)) = 'YES' then 1 else 0)" in ra and "if adm then gset<5> = gnow<5>" in ra
       and all(ra.find(s) > i_if for s in ("gset<1> =", "gset<2> =", "gset<3> =")), "if at %d, read at %d" % (i_if, i_rd))
    ck("GS8", "THE ADMINISTRATOR IS ASKED OF THE KERNEL EACH TIME: read.all asks again (a session can type ADMIN while another page is up), and the Enter handler refuses before it builds a sentence",
       "adm = (if kernel(K$ADMINISTRATOR, -1) then 1 else 0)" in ra and re.search(r"^change:\s*\n\s*if not\(kernel\(K\$ADMINISTRATOR, -1\)\) then\s*\n\s*msg = '[^']*'\s*\n\s*return\s*\n\s*end", pg, re.M) is not None
       and pg.find("sent = (if on.now") > pg.find("^change:" if False else "change:\n"), "")
    ch = block(pg, "change")
    ck("GS9", "ON or OFF is decided from the REGISTER (gset), never from the session (gnow): a gate switched on a moment ago, and not yet in this session, is offered OFF; the sentence is one of the two table "
       "columns; the AI needs the helper (message 11607) and the other three need the register to have been read",
       "on.now = (gset<k> = 1)" in ch and "sent = (if on.now then gcmd.off<k> else gcmd.on<k>)" in ch and "gnow" not in ch and "case gids<k> = 'ai' and not(helper.ok)\n         msg = sysmsg(11607)" in ch and "case gids<k> # 'ai' and not(reg.ok)" in ch
       and ch.count("sent = ") == 1)
    i_on = ch.find("   end else\n      el<-1> = 'ON  - '")
    # 29 Nov 26 (SD Core S.314, the owner: "drop the typed names"): turning a gate ON no longer asks for its name; Run in the box is the one step
    ck("GS10", "turning a gate ON says that a gate off as delivered is being turned on and that it reaches beyond SD, and asks for NO name (S.314: nothing assigns typed, the box is given '', no text says a name is typed); turning it OFF says what it can still do",
       0 < i_on and "Leaving it off is the tighter choice; you decide." in ch[i_on:] and "This gate reaches beyond SD.'" in ch[i_on:]
       and "It will still be able to " in ch[:i_on] and not re.search(r"\btyped\s*=", pg) and "has to be typed" not in pg
       and "call $tk_confirm(sent, el, '', res, cmsg)" in ch[i_on:], "on at %d" % i_on)
    acts = sorted(set(re.findall(r"call \$tk_keys\('add', keys, '[^']+', '[^']+', '([a-z]+)'", pg)))
    ck("GS11", "the key table has exactly: help, change, refresh, quit, and the Esc row that opens the menu bar (the bar runs nothing, a choice is one of those keys) - and 'change' (Enter) is added only for the administrator; there is no key that turns everything on, no queue and no 'tighten'",
       acts == sorted(["help", "change", "refresh", "quit", "menu"]) and "if adm then call $tk_keys('add', keys, 'enter', 'change', 'change', '', 1)" in pg and "case nm = 'enter' or nm = ' '" in pg
       and not re.search(r"case nm = '(?:a|t|r|u)'", pg) and " all" not in re.sub(r"[^\n]*(?:rows? ?|gates? ?)all[^\n]*", "", pg).split("on.key:")[-1].split("redraw:")[0], " ".join(acts))
    ck("GS12", "after a command the state is read again and the whole page is drawn again, and what the status line shows is the verb's own last message, whole (S.300)",
       re.search(r"call \$tk_run\(allow, sent, out, st, err\)[\s\S]*?call \$tk_capt\('last', out, '', said\)[\s\S]*?msg = \(if said # '' then said\[1, 130\] else 'ran, status ' : st\)[\s\S]*?gosub read\.all\s*\n\s*gosub draw\.all", ch) is not None)
    ck("GS13", "the page has a [?] and F1, ? and a click show tool.gates.page, whose record exists with a title, a documentation page and a body of at least two paragraphs",
       pg.count("'tool.gates.page'") == 2 and "call $tk_help('mark', gat.x + gat.w - 5, gat.y + 1, 0, 0)" in pg and "call $tk_help('hit', mev, gat.x + gat.w - 5, gat.y + 1, hit.m)" in pg and raw["help"].split("\n")[0].strip() != ""
       and raw["help"].split("\n")[1].strip() == "gettingstarted-06b-operating-system-access" and len([l for l in raw["help"].split("\n")[2:] if l.strip()]) >= 2)
    dl = block(pg, "draw.all")
    dlst = block(pg, "draw.list")
    drow = block(pg, "draw.row")
    dsrc = block(pg, "draw.source")
    # 12 Nov 26 (S.221, SD Core's S.88 L2 carried): the three boxes are panes of $tk_layout.  The declaration is what the 140 by 43 layout was (bands 1, 2, 3 of 11, 14 and
    # 9 rows by 138: rows 1-11, 12-25, 26-34, since a band starts where the one above ends), and every row the page draws is counted from its pane, so at 140 by 43 the gate
    # rows are at y 3-6, the summary at 8-10, 12 lines of explanation at 13-24 and 7 of source at 27-33, as before; a resize lays the panes out again.
    dly = block(pg, "declare.layout")
    ck("GS14", "the layout fits the 140 by 43 frame: three panes declared 12, 13 and 9 rows by 138 (rows 1-12, 13-25, 26-34 at that size; 17 Nov 26, one row moved for the sixth gate), six gate rows under the "
       "headings (rows 2-7 of the box), the three summary lines below them (rows 8-10), the explanation and the source filling their boxes, all counted from the pane; a resize asks the layout again",
       "ld<1> = 'gates' : @vm : 1 : @vm : 1 : @vm : 12 : @vm : 138 :" in dly and "ld<2> = 'row' : @vm : 2 : @vm : 1 : @vm : 13 : @vm : 138 :" in dly
       and "ld<3> = 'source' : @vm : 3 : @vm : 1 : @vm : 9 : @vm : 138 :" in dly
       and "screen box at gat.x,gat.y size gat.w,gat.h" in dl and "screen box at row.x,row.y size row.w,row.h" in dl and "screen box at src.x,src.y size src.w,src.h" in dl
       and "VIS = 6" in pg and "at tx,gat.y + 1 + r attr" in dlst and "at tx,gat.y + 8 attr" in dlst and "at tx,gat.y + 9 width" in dlst and "at tx,gat.y + 10 width" in dlst
       and "for r = 1 to row.h - 2" in drow and "at row.x + 2,row.y + r width ww" in drow and "for r = 1 to src.h - 2" in dsrc and "at src.x + 2,src.y + r width ww" in dsrc
       and "call $tk_layout('refresh', ctx, '', lchg)\n            gosub get.rects" in pg)
    ck("GS15", "every gate is shown as off as delivered and as reaching beyond SD (nothing is on as delivered, and each one reaches the operating system or beyond SD), and the page says when a change reaches you: "
       "next sign-on three times, at the next request for the AI",
       "fmt('off', '14L') : fmt('yes', '11L')" in dlst and "gwhen = 'next sign-on' : @fm : 'next sign-on' : @fm : 'next sign-on' : @fm : 'at the next request'" in pg)
    ck("GS16", "THE SESSION'S STATE AND THE REGISTER'S ARE TWO COLUMNS: the row says when they differ and that the register is what the next sign-on loads; the AI's two cells are the helper's one setting",
       "'The register says ' : (if gset<k> = 1 then 'ON' else 'off') : ' and this session holds ' : (if gnow<k> = 1 then 'ON' else 'off')" in drow and "gset<4> = gnow<4>" in ra
       and "fmt('This session', '14L') : fmt('Register', '10L')" in dlst)
    ck("GS17", "the page does not tell the administrator to sign in as SDSYS (Solo has no such sign-in: ADMIN is typed after sign-on), says so for a session that is not the administrator, and the help record "
       "says that only the administrator changes a gate",
       "type admin" in raw["page"] and "sign in as" not in pg and "SDSYS" not in raw["page"].split("START-CODE")[-1] and "administrator" in raw["help"])
    ck("GS18", "no gate is turned on by opening the page, by a key that is not Enter or the space bar, or by the mouse: the only place a sentence is built is 'change', and the mouse handler never calls it",
       pg.count("gosub change") == 1 and "gosub change" in block(pg, "on.key") and "gosub change" not in block(pg, "on.mouse") and "gcmd.on" not in pg.split("on.mouse:")[-1].split("change:")[0])
    return rows


def sub(key, old, new):
    def f(raw):
        r = dict(raw)
        if old not in r[key]:
            raise KeyError("%s: %r is not in the file, so the mutant cannot be made" % (key, old[:60]))
        r[key] = r[key].replace(old, new, 1)
        return r
    return f


def setkey(key, val):
    def f(raw):
        r = dict(raw)
        r[key] = val
        return r
    return f


MUTANTS = [
    ("the page is opened for the administrator only", "GS2", sub("page", "call $tk_open('tool.gates', '', ctx, err)", "call $tk_open('tool.gates', 'admin', ctx, err)")),
    ("the page reads before it asks who it is", "GS2", sub("page", "   adm = (if kernel(K$ADMINISTRATOR, -1) then 1 else 0)\n   if adm then void kernel(K$AUDIT", "   gosub read.all\n   adm = (if kernel(K$ADMINISTRATOR, -1) then 1 else 0)\n   if adm then void kernel(K$AUDIT")),
    ("the start line is written for every session", "GS2", sub("page", "if adm then void kernel(K$AUDIT, 'tool start app=tool.gates')", "void kernel(K$AUDIT, 'tool start app=tool.gates')")),
    ("a second audit line", "GS2", sub("page", "   keys = ''\n", "   void kernel(K$AUDIT, 'tool x')\n   keys = ''\n")),
    ("the newvoc entry is missing", "GS1", setkey("newvoc", "")),
    ("the voc_template entry names another program", "GS1", sub("voc", "$tool_gates", "$tool_sessions")),
    ("the page may run another command", "GS3", sub("page", "allow = 'set.os.access set.net.access set.ai set.xfer.access set.jobs.access'", "allow = 'set.os.access set.net.access set.ai set.xfer.access set.jobs.access sh'")),
    ("the page runs a command itself", "GS3", sub("page", "      call $tk_run(allow, sent, out, st, err)\n", "      execute sent capturing out\n")),
    ("the box is skipped", "GS3", sub("page", "   call $tk_confirm(sent, el, '', res, cmsg)\n   if res = 'run' then", "   res = 'run'\n   if res = 'run' then")),
    ("the page writes a file", "GS3", sub("page", "   acc.name = 'sduser'", "   acc.name = 'sduser'\n   write 'x' to acc.f, 'y'")),
    ("the gates are in the wrong order", "GS4", sub("page", "gids = 'sh' : @fm : 'os' : @fm : 'net' : @fm : 'ai' : @fm : 'xfer' : @fm : 'jobs'", "gids = 'os' : @fm : 'sh' : @fm : 'net' : @fm : 'ai' : @fm : 'xfer' : @fm : 'jobs'")),
    ("os is switched with the sh word", "GS4", sub("page", "'set.os.access os on'", "'set.os.access sh on'")),
    ("net uses a word the verb does not take", "GS4", sub("page", "'set.net.access off'", "'set.net.access disable'")),
    ("ai uses another verb", "GS4", sub("page", "'set.ai gate off'", "'set.ai provider none'")),
    ("a seventh gate", "GS4", sub("page", "NG = 6", "NG = 7")),
    ("jobs uses a word the verb does not take", "GS4", sub("page", "'set.jobs.access off'", "'set.jobs.access disable'")),
    ("set.jobs.access does not ask for the administrator", "GS4c", sub("setjobs", "   if not(kernel(K$ADMINISTRATOR, -1)) then\n      stop sysmsg(2001)", "   if 0 then\n      stop sysmsg(2001)")),
    ("set.jobs.access writes another field", "GS4c", sub("setjobs", "if jb.want then acc.new<ACC$JOBS> = 'yes' else acc.new<ACC$JOBS> = 'no'", "if jb.want then acc.new<ACC$XFER> = 'yes' else acc.new<ACC$JOBS> = 'no'")),
    ("xfer uses a word the verb does not take", "GS4", sub("page", "'set.xfer.access off'", "'set.xfer.access disable'")),
    ("set.xfer.access does not ask for the administrator", "GS4b", sub("setxfer", "   if not(kernel(K$ADMINISTRATOR, -1)) then\n      stop sysmsg(2001)", "   if 0 then\n      stop sysmsg(2001)")),
    ("set.xfer.access writes another field", "GS4b", sub("setxfer", "if xf.want then acc.new<ACC$XFER> = 'yes' else acc.new<ACC$XFER> = 'no'", "if xf.want then acc.new<ACC$NET> = 'yes' else acc.new<ACC$XFER> = 'no'")),
    ("a non-administrator is given the register's other states", "GS7", sub("page", "         if adm then\n            reg.ok = 1", "         if 1 then\n            reg.ok = 1")),
    ("the register field of net is the os one", "GS6", sub("page", "acc.rec<ACC$NET>", "acc.rec<ACC$OS.EXEC>")),
    ("the page sets a gate in the kernel", "GS6", sub("page", "gnow<1> = (if kernel(K$SH, -1) then 1 else 0)", "gnow<1> = (if kernel(K$SH, 1) then 1 else 0)")),
    ("the helper is asked for something else", "GS6", sub("page", "kernel(K$AI.STATUS, 0)", "kernel(K$AI.STATUS, 1)")),
    ("a second openpath", "GS7", sub("page", "   helper.ok = 0\n   hj = ''\n", "   openpath @sdsys:@ds:'accounts' to acc2.f then close acc2.f\n   helper.ok = 0\n   hj = ''\n")),
    ("the administrator is not asked again by read.all", "GS8", sub("page", "read.all:\n   adm = (if kernel(K$ADMINISTRATOR, -1) then 1 else 0)\n", "read.all:\n")),
    ("Enter does not refuse a holder", "GS8", sub("page", "   if not(kernel(K$ADMINISTRATOR, -1)) then\n      msg = 'Only the administrator can change a gate: type admin, then open this page again'\n      return\n   end\n", "")),
    ("ON or off follows the session", "GS9", sub("page", "   on.now = (gset<k> = 1)\n", "   on.now = (gnow<k> = 1)\n")),
    ("the AI is changed without the helper", "GS9", sub("page", "      case gids<k> = 'ai' and not(helper.ok)\n         msg = sysmsg(11607)", "      case @false\n         msg = sysmsg(11607)")),
    ("the register need is not checked", "GS9", sub("page", "      case gids<k> # 'ai' and not(reg.ok)", "      case @false")),
    # 29 Nov 26 (SD Core S.314): the mutants that took the name away now bring a name step back, each of which must be caught
    ("a name is asked again when a gate is turned ON", "GS10", sub("page", "      el<-1> = 'This gate reaches beyond SD.'\n", "      el<-1> = 'This gate reaches beyond SD.'\n      typed = gids<k>\n")),
    ("the box is given the gate's name to type", "GS10", sub("page", "   call $tk_confirm(sent, el, '', res, cmsg)\n", "   call $tk_confirm(sent, el, gids<k>, res, cmsg)\n")),
    ("the box says the name has to be typed again", "GS10", sub("page", "'This gate reaches beyond SD.'", "'This gate reaches beyond SD, so its name has to be typed.'")),
    ("a name is asked when a gate is turned OFF", "GS10", sub("page", "   if on.now then\n      el<-1> = 'OFF - '", "   if on.now then\n      typed = gids<k>\n      el<-1> = 'OFF - '")),
    ("the tighter-choice sentence is gone", "GS10", sub("page", "Leaving it off is the tighter choice; you decide.", "You decide.")),
    ("a key that turns everything on", "GS11", sub("page", "   call $tk_keys('add', keys, 'f5', 'refresh', 'refresh', '', 1)\n", "   call $tk_keys('add', keys, 'f5', 'refresh', 'refresh', '', 1)\n   call $tk_keys('add', keys, 'a', 'all on', 'allon', '', 1)\n")),
    ("Enter is offered to every session", "GS11", sub("page", "if adm then call $tk_keys('add', keys, 'enter', 'change', 'change', '', 1)", "call $tk_keys('add', keys, 'enter', 'change', 'change', '', 1)")),
    ("the page is not read again after a command", "GS12", sub("page", "      gosub read.all\n      gosub draw.all\n   end else\n      msg = cmsg", "      gosub draw.all\n   end else\n      msg = cmsg")),
    ("the help key names a record that does not exist", "GS13", sub("page", "call $tk_help('box', 'tool.gates.page', hm, 0, 0)\n         if hm # '' then msg = hm\n      case nm = 'f5'", "call $tk_help('box', 'tool.gates.nopage', hm, 0, 0)\n         if hm # '' then msg = hm\n      case nm = 'f5'")),
    ("the help record names no page", "GS13", sub("help", "06b-operating-system-access", "")),
    ("the second box overruns the third", "GS14", sub("page", "ld<2> = 'row' : @vm : 2 : @vm : 1 : @vm : 13 :", "ld<2> = 'row' : @vm : 2 : @vm : 1 : @vm : 14 :")),
    ("the first summary line is drawn on the sixth gate", "GS14", sub("page", "at tx,gat.y + 8 attr 'bold'", "at tx,gat.y + 7 attr 'bold'")),
    ("a gate row is drawn on the border", "GS14", sub("page", "at tx,gat.y + 1 + r attr (if k = ci", "at tx,gat.y + r attr (if k = ci")),
    ("a resize is not followed", "GS14", sub("page", "            call $tk_layout('refresh', ctx, '', lchg)\n            gosub get.rects\n", "")),
    ("a gate is delivered on", "GS15", sub("page", "fmt('off', '14L') : fmt('yes', '11L')", "fmt('ON', '14L') : fmt('yes', '11L')")),
    ("a change is said to reach the AI at the next sign-on", "GS15", sub("page", "'next sign-on' : @fm : 'at the next request'", "'next sign-on' : @fm : 'next sign-on'")),
    ("the AI's register cell is not the helper's", "GS16", sub("page", "      gset<4> = gnow<4>\n", "")),
    ("the two columns are not told apart", "GS16", sub("page", "fmt('This session', '14L') : fmt('Register', '10L')", "fmt('This session', '14L') : fmt('Session', '10L')")),
    ("the page tells the administrator to sign in as SDSYS", "GS17", sub("page", "type admin, then open this page again", "sign in as SDSYS, then open this page again")),
    ("the mouse changes a gate", "GS18", sub("page", "         ci = my - gat.y - 1\n         gosub redraw\n", "         ci = my - gat.y - 1\n         gosub change\n")),
]


def report(rows):
    bad = 0
    for i, what, ok, detail in rows:
        print("  [%s] %s %s%s" % ("PASS" if ok else "FAIL", i, what, "" if ok or not detail else "   <- " + str(detail)[:200]))
        bad += 0 if ok else 1
    return bad


def selftest(raw):
    base = [r[0] for r in checks(raw) if not r[2]]
    if base:
        print("selftest: the unchanged tree fails %s, so a mutant's own failure cannot be told from the tree's; run the plain check first" % base)
        return 1
    holes = 0
    for name, want, mut in MUTANTS:
        try:
            m = mut(raw)
        except KeyError as exc:
            print("  [FAIL] selftest: %s  <- %s" % (name, exc))
            holes += 1
            continue
        failed = sorted({r[0] for r in checks(m) if not r[2]})
        hit = want in failed
        print("  [%s] selftest: %s is caught by %s (failed: %s)" % ("PASS" if hit else "FAIL", name, want, " ".join(failed) or "none"))
        holes += 0 if hit else 1
    print("selftest: %d mutants, %d not caught" % (len(MUTANTS), holes))
    return 1 if holes else 0


def main(argv):
    raw = load()
    print("test-toolgates-solo-units: tree %s" % os.path.dirname(GPL))
    if not raw["page"]:
        print("test-toolgates-solo-units: CANNOT RUN - %s is not there" % FILES["page"])
        return 2
    rows = checks(raw)
    bad = report(rows)
    print("\ntest-toolgates-solo-units: %d passed, %d failed" % (len(rows) - bad, bad))
    rc = 1 if bad else 0
    if "--selftest" in argv:
        rc = (selftest(raw) or rc)
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
