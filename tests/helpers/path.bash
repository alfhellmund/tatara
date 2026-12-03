# Gemeinsamer Test-Helfer: System-PATH ohne bestimmte Programme.
#
# Ein Verzeichnis, das eines der Programme enthaelt, wird nicht einfach
# weggelassen: auf Linux liegt git in /usr/bin neben bash, jq, sed usw., und
# ohne /usr/bin startet nicht einmal mehr bash. Stattdessen entsteht ein
# Spiegelverzeichnis mit Symlinks auf alle anderen Programme dort.
#
# Aufruf: _path_without <spiegel-basis> <programm>...   -> gibt den PATH aus
_path_without() {
    local base="$1"; shift
    local clean="" dir f name t hit i=0
    local IFS=':'
    for dir in $PATH; do
        [ -n "$dir" ] || continue
        hit=0
        for t in "$@"; do
            [ -e "$dir/$t" ] || [ -e "$dir/$t.exe" ] || [ -e "$dir/$t.cmd" ] && hit=1
        done
        if [ "$hit" -eq 0 ]; then
            clean="${clean:+$clean:}$dir"
            continue
        fi
        i=$((i + 1))
        mkdir -p "$base/mirror$i"
        for f in "$dir"/*; do
            [ -f "$f" ] && [ -x "$f" ] || continue
            name="${f##*/}"
            hit=0
            # Unter Git Bash heisst das Programm git.exe (oder .cmd); [ -e dir/git ]
            # trifft dort auch git.exe, der Namensvergleich muss es ebenso tun.
            for t in "$@"; do
                case "$name" in "$t"|"$t".exe|"$t".cmd) hit=1 ;; esac
            done
            [ "$hit" -eq 1 ] || ln -s "$f" "$base/mirror$i/$name"
        done
        clean="${clean:+$clean:}$base/mirror$i"
    done
    printf '%s' "$clean"
}
