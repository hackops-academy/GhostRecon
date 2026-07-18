#!/bin/bash
#
# GhostRecon v3.0 — Username OSINT Recon Tool
# Original by HackOps Academy (@_hack_ops_)
# v3.0 upgrade: parallel scanning, status-code detection, JSON/CSV export,
#               CLI mode, timeouts, proxy support
#
# Usage:
#   ./GhostRecon.sh                 -> interactive menu
#   ./GhostRecon.sh -u alice        -> scan "alice" non-interactively
#   ./GhostRecon.sh -u alice -j 20  -> 20 parallel workers (default 15)
#   ./GhostRecon.sh -u alice -t 8   -> 8s per-request timeout (default 6)
#   ./GhostRecon.sh -u alice -o csv -> also write results.csv
#   ./GhostRecon.sh -u alice -x socks5h://127.0.0.1:9050  -> route via Tor
#   ./GhostRecon.sh -u alice -q     -> quiet (only print found)
#
set -u

VERSION="3.0"
JOBS=15
TIMEOUT=6
USERNAME=""
PROXY=""
OUT_FORMAT="txt"
QUIET=0

trap 'echo -e "\n[!] Interrupted. Partial results kept in output files."; exit 1' INT

# ---------------------------------------------------------------------------
# Site database: name|url_template|method
#   method: code    -> pure HTTP status code (200=found, 404/410=not found)
#           text    -> status code 200 AND absence of a "not found" marker
#                      (for sites that soft-404 with HTTP 200)
# {} is replaced with the username
# ---------------------------------------------------------------------------
read -r -d '' SITES <<'EOF'
GitHub|https://github.com/{}|code
GitLab|https://gitlab.com/{}|code
Bitbucket|https://bitbucket.org/{}|code
SourceForge|https://sourceforge.net/u/{}|code
Keybase|https://keybase.io/{}|code
Replit|https://replit.com/@{}|code
CodePen|https://codepen.io/{}|code
Docker Hub|https://hub.docker.com/u/{}|code
npm|https://www.npmjs.com/~{}|code
PyPI|https://pypi.org/user/{}|code
HackerNews|https://news.ycombinator.com/user?id={}|text:No such user
HackerOne|https://hackerone.com/{}|code
Product Hunt|https://www.producthunt.com/@{}|code
Dev.to|https://dev.to/{}|code
Medium|https://medium.com/@{}|code
Reddit|https://www.reddit.com/user/{}/about.json|text:"is_suspended"
Twitter/X|https://twitter.com/{}|text:doesn't exist
Instagram|https://www.instagram.com/{}/|text:Page Not Found
TikTok|https://www.tiktok.com/@{}|text:Couldn't find this account
Facebook|https://www.facebook.com/{}|text:this content isn't available
Pinterest|https://www.pinterest.com/{}/|text:not found
Tumblr|https://{}.tumblr.com|code
Snapchat|https://www.snapchat.com/add/{}|text:not found
Twitch|https://www.twitch.tv/{}|text:doesn't exist
YouTube|https://www.youtube.com/@{}|text:This page isn't available
Vimeo|https://vimeo.com/{}|code
SoundCloud|https://soundcloud.com/{}|code
Spotify|https://open.spotify.com/user/{}|code
Last.fm|https://www.last.fm/user/{}|code
Bandcamp|https://{}.bandcamp.com|code
Mixcloud|https://www.mixcloud.com/{}/|code
Steam|https://steamcommunity.com/id/{}|text:The specified profile could not be found
Roblox|https://www.roblox.com/user.aspx?username={}|text:Page cannot be found
Chess.com|https://www.chess.com/member/{}|code
Lichess|https://lichess.org/@/{}|code
Letterboxd|https://letterboxd.com/{}/|code
Goodreads|https://www.goodreads.com/{}|code
Quora|https://www.quora.com/profile/{}|text:Page Not Found
LinkedIn|https://www.linkedin.com/in/{}|code
AngelList|https://angel.co/u/{}|code
Behance|https://www.behance.net/{}|code
Dribbble|https://dribbble.com/{}|code
DeviantArt|https://{}.deviantart.com|code
Flickr|https://www.flickr.com/people/{}|code
500px|https://500px.com/p/{}|code
ArtStation|https://www.artstation.com/{}|code
Mastodon (mastodon.social)|https://mastodon.social/@{}|code
Telegram|https://t.me/{}|text:If you have Telegram
About.me|https://about.me/{}|code
Gravatar|https://en.gravatar.com/{}|text:not activated or has been deleted
Pastebin|https://pastebin.com/u/{}|code
Kaggle|https://www.kaggle.com/{}|code
Codeforces|https://codeforces.com/profile/{}|code
LeetCode|https://leetcode.com/{}/|code
CodeChef|https://www.codechef.com/users/{}|text:not found
Wikipedia (user)|https://en.wikipedia.org/wiki/User:{}|text:does not have a user page
Vine (archive)|https://vine.co/{}|code
Ko-fi|https://ko-fi.com/{}|code
Patreon|https://www.patreon.com/{}|text:not-found
Venmo|https://venmo.com/{}|code
Cash App|https://cash.app/${}|code
EOF

# ---------------------------------------------------------------------------
banner() {
    clear
    echo -e "\e[1;95m"
    echo " @@@@@@@@  @@@  @@@   @@@@@@    @@@@@@  @@@@@@@  @@@@@@@   @@@@@@@@   @@@@@@@   @@@@@@   @@@  @@@"
    echo "@@@@@@@@@  @@@  @@@  @@@@@@@@  @@@@@@@  @@@@@@@  @@@@@@@@  @@@@@@@@  @@@@@@@@  @@@@@@@@  @@@@ @@@"
    echo "!@@        @@!  @@@  @@!  @@@  !@@        @@!    @@!  @@@  @@!       !@@       @@!  @@@  @@!@!@@@"
    echo "!@!        !@!  @!@  !@!  @!@  !@!        !@!    !@!  @!@  !@!       !@!       !@!  @!@  !@!!@!@!"
    echo "!@! @!@!@  @!@!@!@!  @!@  !@!  !!@@!!     @!!    @!@!!@!   @!!!:!    !@!       @!@  @!@  @!@ !!@!"
    echo "!!! !!@!!  !!!@!!!!  !@!  !!!   !!@!!!    !!!    !!@!@!    !!!!!:    !!!       !@!  !!!  !@!  !!!"
    echo ":!!   !!:  !!:  !!!  !!:  !!!       !:!   !!:    !!: :!!   !!:       :!!       !!:  !!!  !!:  !!!"
    echo ":!:   !::  :!:  !:!  :!:  !:!      !:!    :!:    :!:  !:!  :!:       :!:       :!:  !:!  :!:  !:!"
    echo " ::: ::::  ::   :::  ::::: ::  :::: ::     ::    ::   :::   :: ::::   ::: :::  ::::: ::   ::   ::"
    echo " :: :: :    :   : :   : :  :   :: : :      :      :   : :  : :: ::    :: :: :   : :  :   ::    :"
    echo -e "\e[0m"
    echo -e "\e[1;93m[~] GhostRecon v${VERSION} | ${#SITE_ARR[@]} platforms | Made by HackOps Academy | @_hack_ops_\e[0m"
    echo
}

usage() {
    cat <<EOF
GhostRecon v${VERSION} - username OSINT recon

  -u USERNAME   username to search (skips interactive menu)
  -j N          parallel workers (default: $JOBS)
  -t N          per-request timeout in seconds (default: $TIMEOUT)
  -o FORMAT     txt (default), csv, or json
  -x PROXY      proxy URL, e.g. socks5h://127.0.0.1:9050 for Tor
  -q            quiet: only print hits, suppress misses
  -h            show this help
EOF
}

check_deps() {
    for bin in curl; do
        command -v "$bin" >/dev/null 2>&1 || { echo "[!] Missing dependency: $bin"; exit 1; }
    done
}

# check_one NAME URL METHOD USERNAME -> prints "FOUND|NAME|URL" or "MISS|NAME|URL" to stdout
check_one() {
    local name="$1" url_tpl="$2" method="$3" user="$4"
    local url="${url_tpl//\{\}/$user}"
    local curl_opts=(-s -L --max-time "$TIMEOUT" -A "Mozilla/5.0 (X11; Linux x86_64) GhostRecon/${VERSION}")
    [[ -n "$PROXY" ]] && curl_opts+=(--proxy "$PROXY")

    if [[ "$method" == "code" ]]; then
        code=$(curl "${curl_opts[@]}" -o /dev/null -w "%{http_code}" "$url" 2>/dev/null)
        if [[ "$code" =~ ^(200|201|301|302)$ ]]; then
            echo "FOUND|$name|$url"
        else
            echo "MISS|$name|$url|(HTTP $code)"
        fi
    else
        local marker="${method#text:}"
        body=$(curl "${curl_opts[@]}" "$url" 2>/dev/null)
        if [[ -z "$body" ]]; then
            echo "MISS|$name|$url|(no response)"
        elif echo "$body" | grep -qiF "$marker"; then
            echo "MISS|$name|$url"
        else
            echo "FOUND|$name|$url"
        fi
    fi
}
export -f check_one

search_username() {
    local user="$1"
    local outbase="$user"
    local txt="${outbase}.txt"
    local found_count=0 miss_count=0
    local results=()

    echo -e "\n[+] Scanning for username: \e[1;92m$user\e[0m  (${#SITE_ARR[@]} platforms, ${JOBS} parallel, ${TIMEOUT}s timeout)"
    [[ -n "$PROXY" ]] && echo -e "[*] Routing through proxy: \e[1;94m$PROXY\e[0m"
    echo "" > "$txt"

    # Build a temp job list and run in parallel via xargs
    local tmp_jobs
    tmp_jobs=$(mktemp)
    for entry in "${SITE_ARR[@]}"; do
        echo "$entry"
    done > "$tmp_jobs"

    local tmp_results
    tmp_results=$(mktemp)

    export TIMEOUT PROXY VERSION
    while IFS='|' read -r name url method; do
        [[ -z "$name" ]] && continue
        printf '%s\t%s\t%s\t%s\n' "$name" "$url" "$method" "$user"
    done < "$tmp_jobs" | xargs -P "$JOBS" -I{} -d '\n' bash -c '
        IFS=$'"'"'\t'"'"' read -r name url method user <<< "{}"
        check_one "$name" "$url" "$method" "$user"
    ' >> "$tmp_results"

    rm -f "$tmp_jobs"

    while IFS='|' read -r status name url extra; do
        [[ -z "$status" ]] && continue
        if [[ "$status" == "FOUND" ]]; then
            echo -e "\e[1;92m[✔] Found:\e[0m   $name  ($url)"
            echo "$url" >> "$txt"
            results+=("FOUND|$name|$url")
            ((found_count++))
        else
            [[ "$QUIET" -eq 0 ]] && echo -e "\e[1;91m[✘] Not Found:\e[0m $name $extra"
            results+=("MISS|$name|$url")
            ((miss_count++))
        fi
    done < <(sort -t'|' -k1,1r "$tmp_results")
    rm -f "$tmp_results"

    echo -e "\n[*] Done. \e[1;92m$found_count found\e[0m, \e[1;91m$miss_count not found\e[0m out of ${#SITE_ARR[@]}."
    echo -e "[*] Text results: \e[1;94m$txt\e[0m"

    if [[ "$OUT_FORMAT" == "csv" ]]; then
        local csv="${outbase}.csv"
        echo "status,platform,url" > "$csv"
        for r in "${results[@]}"; do
            IFS='|' read -r st nm ur <<< "$r"
            echo "\"$st\",\"$nm\",\"$ur\"" >> "$csv"
        done
        echo -e "[*] CSV results:  \e[1;94m$csv\e[0m"
    elif [[ "$OUT_FORMAT" == "json" ]]; then
        local json="${outbase}.json"
        {
            echo "["
            local first=1
            for r in "${results[@]}"; do
                IFS='|' read -r st nm ur <<< "$r"
                [[ $first -eq 0 ]] && echo ","
                first=0
                printf '  {"status": "%s", "platform": "%s", "url": "%s"}' "$st" "$nm" "$ur"
            done
            echo ""
            echo "]"
        } > "$json"
        echo -e "[*] JSON results: \e[1;94m$json\e[0m"
    fi
}

menu() {
    echo -e "\e[1;96mChoose an option:\e[0m"
    echo "  [1] Enter Username to search"
    echo "  [2] Exit"
    echo -n -e "\n>> "
    read -r choice
    case $choice in
        1)
            read -r -p $'\n[?] Enter username to search: ' username
            search_username "$username"
            ;;
        2) echo -e "\e[1;91m[!] Exiting GhostRecon. Stay anonymous...\e[0m"; exit 0 ;;
        *) echo -e "\e[1;91m[!] Invalid choice. Try again.\e[0m"; sleep 1; banner; menu ;;
    esac
}

# ---------------------------------------------------------------------------
# Parse SITES into an array
declare -a SITE_ARR
while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    SITE_ARR+=("$line")
done <<< "$SITES"

# ---------------------------------------------------------------------------
# CLI args
while getopts "u:j:t:o:x:qh" opt; do
    case $opt in
        u) USERNAME="$OPTARG" ;;
        j) JOBS="$OPTARG" ;;
        t) TIMEOUT="$OPTARG" ;;
        o) OUT_FORMAT="$OPTARG" ;;
        x) PROXY="$OPTARG" ;;
        q) QUIET=1 ;;
        h) usage; exit 0 ;;
        *) usage; exit 1 ;;
    esac
done

check_deps

if [[ -n "$USERNAME" ]]; then
    banner
    search_username "$USERNAME"
    exit 0
fi

banner
while true; do
    menu
done
