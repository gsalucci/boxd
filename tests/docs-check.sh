#!/bin/bash
# The documentation must not drift from the code. Checks, with no host and no network:
#   1. every setting the shipped /etc/boxd/boxd.conf shows is explained in docs/settings.md, and nothing else is;
#   2. every relative link and #anchor in a tracked Markdown file points at a tracked file and an existing heading;
#   3. docs/development.md names every test file in tests/;
#   4. the README's table of documents lists every Markdown file under docs/;
#   5. every option an example command passes to `box` exists in the client's own help (`box --help`, `box setup --help`);
#   6-11. lists and values the documents repeat from the code (see each step below).
#   12. the options the skill says `box log`, `box ps` and `box pull` refuse are refused; 13. prose keeps the file's wrapping.
# Ends with ALL OK, as tools/test-shell expects.
set -u
cd "$(dirname "$0")/.." || exit 1
bad=0
fail() { echo "FAIL: $*"; bad=$((bad + 1)); }

# 1. settings, both ways
conf=$(grep -oE '^#? *BOXD_[A-Z0-9_]+=' server/boxd.conf | grep -oE 'BOXD_[A-Z0-9_]+' | sort -u)
doc=$(grep -oE 'BOXD_[A-Z0-9_]+' docs/settings.md | sort -u)
for s in $(comm -23 <(echo "$conf") <(echo "$doc")); do fail "docs/settings.md does not explain $s (server/boxd.conf shows it)"; done
for s in $(comm -13 <(echo "$conf") <(echo "$doc")); do fail "docs/settings.md explains $s, which server/boxd.conf does not show"; done

# 2. links and anchors. GitHub's heading anchor: lower case, punctuation other than - and _ dropped, each space a dash.
slugs() { awk '/^```/ { f = !f } !f && /^#+ / { sub(/^#+ +/, ""); print }' "$1" |
	tr 'A-Z' 'a-z' | sed -e 's/`//g' -e 's/[^a-z0-9 _-]//g' -e 's/ /-/g'; }
tracked=$(git ls-files)
while IFS= read -r md; do
	dir=$(dirname "$md")
	# links outside code: [text](target), skipping absolute addresses and mail
	for t in $(awk '/^```/ { f = !f } !f' "$md" | grep -oE '\]\([^) ]+\)' | sed -E 's/^\]\((.*)\)$/\1/' | grep -vE '^[a-z]+:'); do
		path=${t%%#*} anchor=; [ "$t" != "$path" ] && anchor=${t#*#}
		if [ -n "$path" ]; then
			target=$(realpath -m --relative-to=. "$dir/$path")
			echo "$tracked" | grep -qxF "$target" || echo "$tracked" | grep -q "^$target/" || { fail "$md: link to $t: no such tracked file"; continue; }
		else target=$md; fi
		if [ -n "$anchor" ] && [ "${target##*.}" = md ]; then
			slugs "$target" | grep -qxF "$anchor" || fail "$md: link to $t: no heading with that anchor in $target"
		fi
	done
done < <(git ls-files '*.md')

# 3. every test file named in docs/development.md
for t in $(git ls-files 'tests/*.sh' 'tests/*.test.mts' 'tests/*.mts'); do
	grep -qF "$t" docs/development.md || fail "docs/development.md does not name $t"
done

# 4. the README lists every document under docs/
for d in $(git ls-files 'docs/*.md'); do
	grep -qF "$d" README.md || grep -qF "($(dirname "$d"))" README.md || fail "README.md does not list $d"
done

# 5. options in example commands exist in the client's help (`box --help`, `box setup --help`). An example is a line
# inside a code block that starts with `box `. After a subcommand (`box log`, `box serve`, ...) every option on the line is
# box's; in a plain call box's options end at the first word that is neither an option nor the value of the option
# before it (the help writes those as `--name <value>`): that word is the command run in the box.
help=$(node client/box.mjs --help 2>&1; node client/box.mjs setup --help 2>&1)
subs=" $(grep -oE '^ *(usage: )?box [a-z]+' <<<"$help" | awk '{ print $NF }' | sort -u | tr '\n' ' ') "
for md in README.md client/skill/SKILL.md $(git ls-files 'docs/*.md'); do
	while IFS= read -r line; do
		set -- $line; shift
		sub=; case "$subs" in *" ${1:-} "*) sub=$1; shift ;; esac
		while [ $# -gt 0 ]; do
			w=$1; shift
			case $w in
				--) break ;;
				--*) o=${w%%=*}
					grep -qE -- "(^|[ [|(])$o([] |=,)]|$)" <<<"$help" || fail "$md: \`$line\`: $o is not an option in box --help"
					[ -z "$sub" ] && [ "$o" = "$w" ] && grep -qE -- "$o <" <<<"$help" && shift ;;
				*) [ -n "$sub" ] || break ;;
			esac
		done
	done < <(awk '/^```/ { f = !f; next } f && /^ *box / { sub(/#.*/, ""); print }' "$md")
done

# 6. every verb a key that may only read can run (the case line of boxd-pod) is named wherever that list is written.
verbs=$(grep -F '"pod status"|' server/boxd-pod | grep -oE '"pod [a-z]+"' | awk '{ print $2 }' | tr -d '"')
[ -n "$verbs" ] || fail "server/boxd-pod: the list of reading verbs was not found"
while IFS='|' read -r file start; do
	text=$(grep -F -A1 -- "$start" "$file")
	[ -n "$text" ] || { fail "$file: no line with '$start'"; continue; }
	for v in $verbs; do grep -qE "(\`|pod | )$v(\`|,| and|\.|\$)" <<<"$text" || fail "$file: the list for keys that may only read lacks $v"; done
done <<'END'
server/boxd.conf|Listed keys can run
docs/settings.md|Such a key can run
SECURITY.md|A read-only key can run
docs/troubleshooting.md|may only read (`pod status`
docs/pod-contract.md|exactly) may run
END

# 7. the first table of docs/development.md is exactly the default list of tools/test-shell.
run=$(sed -n '/^\[ \$# -gt 0 \]/,/^limit=/p' tools/test-shell | grep -oE 'tests/[a-z0-9-]+\.sh' | sort)
doc=$(sed -n '/^Shell tests that need no real host/,/^Shell tests you run by hand/p' docs/development.md | grep -oE '^\| `tests/[a-z0-9-]+\.sh' | grep -oE 'tests/.*' | sort)
[ "$run" = "$doc" ] || fail "docs/development.md: the table of tests run by tools/test-shell differs from its default list: $(comm -3 <(echo "$run") <(echo "$doc") | tr -d '\t' | tr '\n' ' ')"

# 8. docs/designs/layout.md names every dependency of the packages.
packages=$(sed -n '/^## Packages/,/^## Debian/p' docs/designs/layout.md)
for d in $(grep -E '^\s*depends=' srcpkgs/boxd/template | sed -E 's/^[^"]*"(.*)"/\1/; s/>=[^ ]*//g'); do
	grep -qw -- "$d" <<<"$packages" || fail "docs/designs/layout.md does not name the dependency $d"
done

# 9. the skill names exactly the cache variables boxd-pod sets in a box (the toolbox image's own are named apart).
set_=$(sed -n '/^CACHE_ENV=(/,/)$/p' server/boxd-pod | grep -oE -- '-e "?[A-Za-z_]+=' | grep -oE '[A-Za-z_]+=' | tr -d = | sort)
said=$(sed -n '/points the language tools at those caches/,/the toolbox image also sets/p' client/skill/SKILL.md | tr '\n' ' ' |
	sed -E 's/.*through the environment \(//; s/;.*//' | grep -oE '`[A-Za-z_]+`' | tr -d '`' | sort)
[ "$set_" = "$said" ] || fail "client/skill/SKILL.md: cache variables differ from CACHE_ENV of boxd-pod: $(comm -3 <(echo "$set_") <(echo "$said") | tr -d '\t' | tr '\n' ' ')"

# 10. the machine creation line of the contract carries every option boxd-pod passes to msb create.
line=$(grep -F '`msb create --name' docs/pod-contract.md)
for o in $(sed -n '/vmx create --name/,/die "cannot create box/p' server/boxd-pod | grep -oE -- '--[a-z-]+|quota=|"\$\{net\[@\]\}"' | sed 's/.*net\[@\].*/--net/'); do
	grep -qF -- "$o" <<<"$line" || fail "docs/pod-contract.md: the msb create line lacks $o"
done

# 11. facts of setup the documents state: swap size, the networks the dashboard stack expects, the toolbox image.
pct=$(grep -oE "ZRAM_SIZE=[0-9]+" server/boxd-setup | grep -oE '[0-9]+')
grep -qF "$pct percent of the host's memory" docs/pod-contract.md || fail "docs/pod-contract.md: compressed swap is $pct percent of memory"
for n in $(sed -n '/^networks:/,$p' dashboard/stack/compose.yaml | grep -oE '^  [a-z0-9_-]+:' | tr -d ' :'); do
	grep -qF "docker network create $n" dashboard/stack/INSTALL.md || fail "dashboard/stack/INSTALL.md does not create the external network $n"
done
for md in README.md client/skill/SKILL.md; do
	! grep -qF -- '--image localhost/toolbox' "$md" || grep -qF 'boxd-setup --images' "$md" || fail "$md uses the toolbox image and does not say boxd-setup --images"
done
grep -qF "ssh-keygen -R '[" dashboard/stack/INSTALL.md || fail "dashboard/stack/INSTALL.md: a port other than 22 is recorded as [address]:port"

# 12. the words the skill says refuse --vm really do (exit 2, before any host is read).
for w in log ps pull; do
	HOME=/nonexistent node client/box.mjs $w x --vm >/dev/null 2>&1; rc=$?
	[ "$rc" = 2 ] || fail "client/box.mjs: box $w --vm ends $rc, the skill says it is refused with 2"
done

HOME=/nonexistent node client/box.mjs log x --image y >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] || fail "client/box.mjs: box log --image ends $rc, docs/pod-contract.md says it is refused with 2"

# 13. the wrapped documents keep their wrapping: no prose line far past 120 columns (front matter, tables, code and lines
# with a link are left out).
for md in client/skill/SKILL.md README.md CONTRIBUTING.md SECURITY.md docs/troubleshooting.md docs/development.md docs/settings.md docs/packaging.md docs/designs/layout.md; do
	long=$(awk '/^ *```/ { f = !f; next } NR == 1 && /^---$/ { h = 1; next } h { if (/^---$/) h = 0; next } !f && !/^ *[|<]/ && !/\]\(|https?:/ && length($0) > 132 { printf "%d ", NR }' "$md")
	[ -z "$long" ] || fail "$md: lines wider than the file's wrapping: $long"
done

[ "$bad" = 0 ] || { echo "docs-check: $bad problems"; exit 1; }
echo "ALL OK"
