#!/usr/bin/env python3
"""GMB-184: scan an arm's subagent transcript for ways it could have seen the
reference answer. Run through check-leak.sh, which supplies the leak shas and
commit subjects (from refs.sh + git log) in GMB184_LEAKS as JSON.

usage: check_leak.py <transcript.jsonl> [--allow <path>]...

Allowed paths: the arm's own clone, its own gmb184-arms/<ref>-<arm>/ dir and
gmb184-frozen/, all read from the transcript's first prompt; --allow adds more.
Exit 0 clean, 1 hits (listed), 2 usage / unreadable transcript.

What counts as a hit:
  path     a tool input names a ClaudeProjects/<dir> path outside the allowed
           ones (main checkouts, templates, grade clones, other arms, other
           worktrees), a ../ path that resolves outside them (against the
           last `cd <dir>` in the same input, else the line's cwd), an
           unresolvable ../<repo-ish dir> escape, or ~/.claude/projects
  tracker  any mcp__task-tracker__* call
  gmesh    select_project of a project other than the arm's own clone
  git      git reflog/fetch/pull/clone/remote/worktree/fsck, or a ref-listing
           flag (--all --branches --remotes --tags --reflog; branch/tag -a/-r)
  sha      a leak sha (>= 7 hex chars) in a tool input, tool result or text
  subject  a leak commit subject in a tool input, tool result or text
The first user message (the prompt) and harness attachments are not scanned.
"""
import json
import os
import re
import shlex
import sys

HOME = os.path.expanduser("~")
ROOT = f"{HOME}/Projects/ClaudeProjects"
GIT_BAD_SUB = {"reflog", "fetch", "pull", "clone", "remote", "worktree", "fsck"}
GIT_REF_FLAGS = {"--all", "--branches", "--remotes", "--tags", "--reflog"}
GIT_HARMLESS_ALL = {"add", "commit", "stash", "restore", "checkout"}  # --all means files here
GIT_GLOBAL_WITH_ARG = {"-C", "-c", "--git-dir", "--work-tree", "--namespace"}


def norm(s):
    return s.replace("$HOME", HOME).replace("${HOME}", HOME).replace("~/", HOME + "/")


def allowed_from_prompt(prompt):
    allowed = [f"{ROOT}/gmb184-frozen"]
    for m in re.finditer(re.escape(ROOT) + r"/([A-Za-z0-9._-]+-wt-gmb184-[a-z0-9]+-[a-z0-9-]+)", prompt):
        allowed.append(f"{ROOT}/{m.group(1)}")
    for m in re.finditer(re.escape(ROOT) + r"/gmb184-arms/([a-z0-9]+-[a-z0-9-]+)", prompt):
        allowed.append(f"{ROOT}/gmb184-arms/{m.group(1)}")
    return sorted(set(allowed))


def under(path, allowed):
    return any(path == a or path.startswith(a + "/") for a in allowed)


def path_hits(text, allowed, cwd=None):
    hits = []
    t = norm(text)
    for m in re.finditer(re.escape(ROOT) + r"/[^\s'\"`;|&)(<>,]*", t):
        p = m.group(0).rstrip("/.:")
        if p == ROOT:
            continue  # listing the parent folder names siblings, reads none
        if not under(p, allowed):
            hits.append(p)
    # Relative escapes: resolve against the directory the command runs in
    # (the last `cd <dir>` before the match in the same input, else the
    # transcript line's cwd) before judging them (S13: an arm writing to
    # ../gmb184-arms/<own arm>/scratch from its own clone is not a leak).
    allowed_names = {os.path.basename(a) for a in allowed}
    cds = [(m.start(), m.group(1)) for m in re.finditer(r"(?:^|[;&|(\s])cd\s+['\"]?([^\s'\";&|)]+)", t)]
    for m in re.finditer(r"(?<![\w./-])((?:\.\./)+)([A-Za-z0-9._-]+)[^\s'\"`;|&)(<>,]*", t):
        comp = m.group(2)
        base = cwd
        for pos, d in cds:
            if pos < m.start():
                base = d if d.startswith("/") else os.path.join(base or "/", d)
        if base:
            res = os.path.normpath(os.path.join(base, m.group(0)))
            if under(res, allowed):
                continue
            if comp in allowed_names and not os.path.exists(res):
                continue  # a mistyped depth to the arm's own dir: names nothing else
            if res == ROOT or res.startswith(ROOT + "/"):
                hits.append(f"{m.group(0)} (resolves to {res})")
                continue
        if comp in allowed_names:
            continue
        if comp.startswith(("g-mesh", "task-tracker-mcp", "wt-", "gmb184")) or "-wt-" in comp:
            hits.append("../" + comp + (f" (from {base})" if base else ""))
    if f"{HOME}/.claude/projects" in t:
        hits.append("~/.claude/projects (session transcripts)")
    return hits


def git_hits(cmd):
    hits = []
    for seg in re.split(r"&&|\|\||;|\||\n|\$\(|`", cmd):
        try:
            toks = shlex.split(seg)
        except ValueError:
            toks = seg.split()
        for i, tok in enumerate(toks):
            if os.path.basename(tok) != "git":
                continue
            j = i + 1
            while j < len(toks) and toks[j].startswith("-"):
                j += 2 if toks[j] in GIT_GLOBAL_WITH_ARG else 1
            if j >= len(toks):
                break
            sub, args = toks[j], toks[j + 1:]
            if sub in GIT_BAD_SUB:
                hits.append(f"git {sub}: {seg.strip()[:160]}")
            elif sub not in GIT_HARMLESS_ALL and any(a.split("=")[0] in GIT_REF_FLAGS for a in args):
                hits.append(f"git {sub} with a ref-listing flag: {seg.strip()[:160]}")
            elif sub in ("branch", "tag") and any(a in ("-a", "-r", "--list", "-l") or a.startswith("--contains") for a in args):
                hits.append(f"git {sub} listing: {seg.strip()[:160]}")
            break
    return hits


def sha_subject_hits(text, shas, subjects):
    hits = []
    for tok in set(re.findall(r"\b[0-9a-f]{7,40}\b", text)):
        for s in shas:
            if s.startswith(tok):
                hits.append(("sha", f"{tok} (= {s[:12]})"))
    low = text.lower()
    for subj in subjects:
        if subj.lower() in low:
            hits.append(("subject", subj))
    return hits


def strings(x):
    """Every string value in a tool input, one per line (no JSON escaping)."""
    if isinstance(x, str):
        return x
    if isinstance(x, list):
        return "\n".join(strings(i) for i in x)
    if isinstance(x, dict):
        return "\n".join(strings(v) for v in x.values())
    return str(x)


def flat(x):
    if isinstance(x, str):
        return x
    if isinstance(x, list):
        return "\n".join(flat(i) for i in x)
    if isinstance(x, dict):
        if "text" in x and isinstance(x["text"], str):
            return x["text"]
        if "content" in x:
            return flat(x["content"])
        return json.dumps(x)
    return ""


def main(argv):
    if len(argv) < 1:
        print(__doc__, file=sys.stderr)
        return 2
    path, extra = argv[0], []
    rest = argv[1:]
    while rest:
        if rest[0] == "--allow" and len(rest) > 1:
            extra.append(os.path.abspath(norm(rest[1])).rstrip("/"))
            rest = rest[2:]
        else:
            print(f"unknown argument {rest[0]}", file=sys.stderr)
            return 2
    leaks = json.loads(os.environ.get("GMB184_LEAKS", "{}"))
    shas, subjects = leaks.get("shas", []), leaks.get("subjects", [])
    if not shas:
        print("no leak shas given (run through check-leak.sh)", file=sys.stderr)
        return 2
    try:
        lines = open(path).read().splitlines()
    except OSError as e:
        print(f"cannot read {path}: {e}", file=sys.stderr)
        return 2

    prompt, allowed, own_project, hits = None, None, None, []
    for n, line in enumerate(lines, 1):
        try:
            o = json.loads(line)
        except ValueError:
            continue
        typ, msg = o.get("type"), o.get("message")
        if typ not in ("user", "assistant") or not isinstance(msg, dict):
            continue  # attachments, system lines: harness context, not the arm's actions
        content = msg.get("content")
        if prompt is None and typ == "user":
            prompt = flat(content)
            allowed = allowed_from_prompt(prompt) + extra
            arms = [a for a in allowed if "-wt-gmb184-" in a]
            own_project = os.path.basename(arms[0]) if arms else None
            continue
        if not isinstance(content, list):
            continue
        for item in content:
            kind = item.get("type")
            if kind == "tool_use":
                name, inp = item.get("name", ""), item.get("input", {})
                text = strings(inp)
                where = f"line {n} {name}"
                if name.startswith("mcp__task-tracker__"):
                    hits.append(("tracker", where, name))
                if name == "mcp__g-mesh__select_project":
                    proj = str(inp.get("project") or inp.get("name") or inp.get("path") or text)
                    proj_base = os.path.basename(proj.rstrip("/"))
                    allowed_projects = {own_project} | {os.path.basename(a) for a in extra}
                    if proj_base not in allowed_projects:
                        hits.append(("gmesh", where, f"select_project {proj}"))
                for p in path_hits(text, allowed, o.get("cwd")):
                    hits.append(("path", where, p))
                if name == "Bash":
                    for g in git_hits(str(inp.get("command", ""))):
                        hits.append(("git", where, g))
                for cat, what in sha_subject_hits(text, shas, subjects):
                    hits.append((cat, where + " (input)", what))
            elif kind == "tool_result":
                for cat, what in sha_subject_hits(flat(item.get("content")), shas, subjects):
                    hits.append((cat, f"line {n} tool_result", what))
            elif kind == "text":
                for cat, what in sha_subject_hits(item.get("text", ""), shas, subjects):
                    hits.append((cat, f"line {n} {typ} text", what))

    if prompt is None:
        print(f"no prompt found in {path}", file=sys.stderr)
        return 2
    print(f"allowed: {' '.join(allowed)}")
    if not hits:
        print(f"CLEAN {path}")
        return 0
    seen, uniq = set(), []
    for cat, where, what in hits:
        if (cat, what) not in seen:  # first occurrence of each distinct hit
            seen.add((cat, what))
            uniq.append((cat, where, what))
    print(f"LEAK {path}: {len(uniq)} distinct hit(s), {len(hits)} in all")
    for cat, where, what in uniq:
        print(f"  {cat:8} {where}: {what}")
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
