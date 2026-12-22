#!/bin/sh
# changelog-deps.sh — dependency bumps since the last release, as a table.
#
#   changelog-deps.sh [-g grep] [-s since]     Markdown table on stdout
#
# Reads bump commits (subjects matching -g, a POSIX basic regex; default
# '^chore(deps') in since..HEAD. -s defaults to the nearest vX.Y.Z or
# v-X.Y.Z tag; prereleases (vX.Y.Z-dev.1) are skipped, so the bumps before
# them still reach the final release. No bumps: empty output, success.
#
# A subject is "<artifact> [from <old>] to <new>[ and <new>...] [<notes>]",
# after any "type(scope):" prefix and a leading bump/bumped/update/updated.
# One row per artifact version: "postgresql to v18.7 and v16.16" gives a
# postgresql 16 row and a postgresql 18 row. Repeated bumps collapse: the
# new version is the newest bump's. The old version is the first bump's
# "from"; else the newest earlier release notes that name the artifact
# (annotated release tags up to -s: a table row, or a "Dependency
# updates:" line); else the newest bump commit before the window; else "—".
#
# Different notes give different rows, except "(#N)" and "in the <name>
# group": Notes shows those, but they do not split an artifact. A grouped
# Dependabot subject names no versions, so its rows come from the "Updates
# `<artifact>` from <old> to <new>" lines of the commit body.
set -eu
grep_re='^chore(deps' since=
while getopts g:s: opt; do
    case $opt in g) grep_re=$OPTARG ;; s) since=$OPTARG ;; *) exit 2 ;; esac
done
[ -n "$since" ] || since=$(git describe --tags --match 'v[0-9]*' --match 'v-[0-9]*' \
    --exclude 'v[0-9]*-*' --exclude 'v-[0-9]*-*' --abbrev=0 2>/dev/null || true)

subjects() {   # <tag> <range>: one "<tag><TAB><subject>" per bump, oldest first
    git log --reverse --no-merges --format='%x01%s%n%b' --grep="$grep_re" "$2" -- 2>/dev/null \
    | awk -v tag="$1" '
    function flush() { if (subj != "" && !listed) print tag "\t" subj }
    { sub(/\r$/, "") }
    /^\001/ {
        flush(); subj = substr($0, 2); listed = 0; group = pr = ""
        if (subj !~ / (from|to) v?[0-9]/ && match(subj, /the [^ ]+ group/)) {
            group = " in " substr(subj, RSTART, RLENGTH)
            if (match(subj, / \(#[0-9]+\)$/)) pr = substr(subj, RSTART)
        }
        next
    }
    group != "" && /^Updates `[^`]+` from [^ ]+ to [^ ]+$/ {
        gsub(/`/, ""); sub(/^Updates /, "")
        print tag "\tdeps: bump " $0 group pr; listed = 1
    }
    END { flush() }'
}
# Earlier release notes, oldest first: "A<n><TAB><subject>" per artifact
# version they name; one release's rows share <n> so its versions combine.
notes() {
    n=0
    git for-each-ref --merged="$since" --sort=creatordate --format='%(objecttype) %(refname:short)' refs/tags \
    | while read -r type tag; do
        [ "$type" = tag ] || continue
        n=$((n + 1))
        git tag -l --format='%(contents)' "$tag" | awk -v id="A$n" '
        function trim(x) { gsub(/^[ \t]+|[ \t]+$/, "", x); return x }
        /^\|/ {
            split($0, c, "|"); name = trim(c[2]); new = trim(c[4]); note = trim(c[5])
            if (new ~ /^v?[0-9]/) print id "\t" name " to " new (note == "" ? "" : " " note)
            next
        }
        /Dependency updates:/ {
            s = $0; sub(/.*Dependency updates: */, "", s); sub(/\.$/, "", s)
            k = split(s, b, "; "); for (i = 1; i <= k; i++) print id "\t" b[i]
        }'
    done
}
{
    [ -z "$since" ] || { subjects C "$since"; notes; }
    subjects W "${since:+$since..}HEAD"
} | sed -E 's/	[^:	]*: */	/; s/	(bump|bumped|update|updated) +/	/I' | awk -F '	' '
function isver(w) { return w ~ /^v?[0-9]/ }
function major(v) { sub(/^v/, "", v); sub(/\..*/, "", v); return v + 0 }
function join(a, b) { return a (a == "" || b == "" ? "" : " ") b }
function words(  out) {   # versions joined by "and", from w[i] on
    out = ""
    while (i <= n && isver(w[i])) {
        out = join(out, w[i++])
        if (i < n && w[i] == "and" && isver(w[i + 1])) i++
    }
    return out
}
# Sets N, F, T and R; and what does not split rows: G (group) and P (PRs).
function parse(s) {
    N = F = T = R = G = P = ""; i = 1
    while (match(s, /\(#[0-9]+(, #[0-9]+)*\)/)) {
        P = P (P == "" ? "" : ", ") substr(s, RSTART + 1, RLENGTH - 2)
        s = substr(s, 1, RSTART - 1) substr(s, RSTART + RLENGTH)
    }
    n = split(s, w, " ")
    while (i <= n && !((w[i] == "from" || w[i] == "to") && i < n && isver(w[i + 1])))
        N = join(N, w[i++])
    if (i <= n && w[i] == "from") { i++; F = words() }
    if (i <= n && w[i] == "to") { i++; T = words() }
    while (i <= n) R = join(R, w[i++])
    if (match(R, /in the [^ ]+ group( across [0-9]+ director(y|ies))?/)) {
        G = substr(R, RSTART, RLENGTH); sub(/ across .*/, "", G)
        R = substr(R, 1, RSTART - 1) substr(R, RSTART + RLENGTH)
        gsub(/  +/, " ", R); gsub(/^ | $/, "", R)
    }
}
function addprs(k, list,  a, c, j) {
    c = split(list, a, ", ")
    for (j = 1; j <= c; j++) if (!((k, a[j]) in seen)) {
        seen[k, a[j]] = 1; prs[k] = prs[k] (prs[k] == "" ? "" : ", ") a[j]
    }
}
{
    parse($2); k = N SUBSEP R
    if ($1 == "C") { if (T != "") before[k] = T; next }
    if ($1 ~ /^A/) {
        if (T != "") { before[k] = bid[k] == $1 ? before[k] " " T : T; bid[k] = $1 }
        next
    }
    if (!(k in name)) { order[++m] = k; name[k] = N; notes[k] = R; old[k] = F }
    if (T != "") new[k] = T
    if (G != "") group[k] = G
    addprs(k, P)
}
END {
    if (!m) exit
    print "| Artifact | Old version | New version | Notes |"
    print "|----------|-------------|-------------|-------|"
    for (j = 1; j <= m; j++) {
        k = order[j]; o = old[k] != "" ? old[k] : before[k]
        note = join(join(notes[k], group[k]), prs[k] == "" ? "" : "(" prs[k] ")")
        no = split(o, ov, " "); nn = split(new[k], nv, " ")
        for (a = 2; a <= nn; a++)   # ascending major
            for (b = a; b > 1 && major(nv[b]) < major(nv[b - 1]); b--) { t = nv[b]; nv[b] = nv[b - 1]; nv[b - 1] = t }
        if (!nn) { nn = 1; nv[1] = "—" }
        for (a = 1; a <= nn; a++) {
            ver = "—"
            if (no == 1 && nn == 1) ver = ov[1]
            else for (b = 1; b <= no; b++) if (major(ov[b]) == major(nv[a])) ver = ov[b]
            printf "| %s | %s | %s | %s |\n", name[k], ver, nv[a], note
        }
    }
}'
