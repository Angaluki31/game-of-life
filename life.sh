#!/bin/bash
# life: Conway's game of life in the terminal.
# A live cell with 2 0r 3 live neighbor survives. A dead cell with exactly 3 is born.
# The world is a SPARSE set (only the live cells are stored), so one generation costs time proportional
# to the number of live cells, not to the size of the grid.

declare -A live cnt seen PAT 
born=()
died=()
W=0; H=0
delay=100
wrap=true
ascii=false
quiet=false
maxgen=0
density=0
pattern=""
file=""
gen=0; pop=0; hash=0; period=0;CH=0
paused=false
pnote=""
msg=""
STATUS=""
frame=""
draw=false
ui=false
saved_tty=""
PERR=""
pidx=0
ON="■"
OFF=" "

PAT[glider]='.0./..0/000'
PAT[blinker]='000'
PAT[toad]='.000/000.'
PAT[beacon]='00../00../..00/..00'
PAT[pulsar]='..000...000../............../0....0.0....0/0....0.0....0/0....0.0....0/..000...000../........../..000...000../0...0.0...0/0...0.0....0/........../..000...000..'
PAT[lwss]='.0..0/0..../0...0/0000.'
PAT[rpentomino]='.00/00./.0.'
PAT[acorn]='.0...../...0.../00..000'
PAT[gun]='................................0/.....................0.0/.............00.......00...........00/..........0...0....00..............00/00...........0.......0...00/00.........0...0.00....0.0/............0.......0......0/...........0....0/..........00'
PNAMES=(glider blinker toad beacon lwssrpentominoacorn gun)

# The pulsar rows above are 13 wide; the blank rows are written as 13 dots.

Usage() {
    cat << 'EOF'
Usage: bash life.sh [options]
    -p NAME     start with a built-in pattern (see -l)
    -f FILE     start from a pattern file (plain text: 0 = alive, . = dead, ! = comment)
    -r PCT      fill the grid randomly, PCT percent alive (default when nothing else is given: 25)
    -w N -h N   grid size in cells (default: fits your terminal)
    -s MS       delay between generations in milliseconds (default 100)
    -e          dead edges: cells beyond the border stay dead (default: the world wraps around)
    -a          plain ASCII characters instead of block characters
    -g N        stop after N generations
    -q          no display: run until the pattern repeats or dies, then print the result
    -l          list the built-in patterns

Keys: space pause   n step      + - speed   r random    c clear     p next pattern      s save      q quit
EOF
    exit 2
}

die() {
    echo "life: $*" >&2
    exit 1
}

# The world
# A cheap hash of one cell. The hash of a whole world is the SUM of its cells' hashes, so adding or 
# removing one cell updates it in a single step, whatever the order.
cell_hash() {
    CH=$(( (($1 + 1)* 73856093) ^ (($2 + 1) * 19349663) ))
}

add_cell() {
    local k="$1,$2"
    [ -z "${live[$k]}" ] || return 0
    live[$k]=1
    cell_hash "$1" "$2"
    hash=$((hash + CH))
}

reset_world() {
    live=()
    seen=()
    hash=0
    gen=0
    period=0
    pnote=""
}

# Remember the starting state, so a later repeat of it can be recognised 
mark_start() {
    pop=${#live[@]}
    seen[$hash]="0:$pop"
}

# Places pattern rows (like ".0." / "..0" / "000") in the middle of the grid 
place_rows() {
    local -a rows=("$@")
    local ph=${#rows[@]} pw=0 row x y ox oy ch 

    for row in "${rows[@]}"; do 
        (( ${#row} > pw )) && pw=${#row}
    done 

    if (( pw > W || ph > H )); then 
        PERR="the pattern is ${pw}x${ph} but the grid is only ${W}x${H} (use -w and -h, or a bigger terminal)"
        return 1
    fi 

    ox=$(((W - pw) / 2))
    oy=$(((H - ph) / 2))

    for ((y = 0; y < ph; y++)); do 
        row="${rows[y]}"
        for ((x = 0; x < ${#row}; x++)); do 
            ch="${row:x:1}"
            case "$ch" in 
                0 | o | '#') add_cell $((ox + x)) $((oy + y)) ;;
            esac
        done 
    done 
}

load_named() {
    local name="$1"
    local -a rows 
    if ! [[ "$name" =~ ^[a-z0-9]+$ ]] || [ -z "${PAT[$name]+x}" ]; then 
        PERR="unknown pattern '$name' (see: bash life.sh -l)"
        return 1
    fi 
    IFS=/ read -ra rows <<< "${PAT[$name]}"
    place_rows "${rows[@]}"
}

load_file() {
    local f="$1" line 
    local -a rows=()

    if ! { [ -r "$f" ] && [ ! -d "$f" ]; }; then 
        PERR="cannot read '$f'"
        return 1
    fi 

    while IFS= read -r line || [ -n "$line" ]; do 
        line="${line%$'\n'}"
        [[ "$line" == '!'* ]] && continue
        rows+=("$line")
    done 

    if [ "${#rows[@]}" -eq 0 ]; then
        PERR="'$f' contains no pattern"
        return 1
    fi 
    place_rows "${rows[@]}"
}

randomize() {
    local x y pct="${1:-25}"
    for ((y = 0; y < H; y++)); do 
        for ((x = 0; x < W; x++)); do 
            (( RANDOM % 100 < pct )) && add_cell "$x" "$y"
        done 
    done 
}

# One generation 

# Instead of asking every cell "how many neighbors do I have?", every LIVE cell adds one to the counter 
# of each of its 8 neighbours. Only cells next to a live cell ever get a counter, so empty space costs
# nothing.

step() {
    local key x y dx dy nx ny k c seq
    born=()
    died=()
    cnt=()
    frame=""

    for key in "${!live[@]}"; do 
        x=${key%,*}
        y=${key#*,}
        for dy in -1 0 1; do 
            for dx in -1 0 1; do 
                [ "$dx$dy" = "00" ] && continue 
                nx=$((x + dx))
                ny=$((y + dy))
                if [ "$wrap" = true ]; then 
                    nx=$(((nx + W) % W))
                    ny=$(((ny + H) % H))
                elif ((nx < 0 || nx >= W || ny < 0 || ny >= H)); then 
                    continue 
                fi 
                k="$nx,$ny"
                cnt[$k]=$((${cnt[$k]:-0} + 1))
            done 
        done 
    done 

    for k in "${!cnt[@]}"; do 
        c=${cnt[$k]}
        if [ -n "${live[$k]}" ]; then 
            ((c == 2 || c == 3)) || died+=("$k")
        elif ((c == 3)); then 
            born+=("$k")
        fi 
    done 

    # Live cells that were never counted have no live neighbors, so they die 
    for k in "${!live[@]}"; do 
        [ -z "${cnt[$k]}" ] && died+=("$k")
    done 

    for k in "${died[@]}"; do 
        unset "live[$k]"
        x=${k%,*}
        y=${k#*,}
        cell_hash "$x" "$y"
        hash=$((hash - CH))
        if [ "$draw" = true ]; then 
            printf -v seq '\033[%d;%dH%s' $((y + 2)) $((x * 2 + 1)) "$OFF"
            frame+="$seq"
        fi 
    done 

    for k in "${born[@]}"; do 
        live[$k]=1
        x=${k%,*}
        y=${k#*,}
        cell_hash "$x" "$y"
        hash=$((hash + CH))
        if [ "$draw" = true ]; then 
            printf -v seq '\033[%d;%dH%s' $((y + 2)) $((x * 2 + 1)) "$ON"
            frame+="$seq"
        fi 
    done 

    gen=$((gen + 1))
    pop=${#live[@]}

    # Has this exact world been sent before? Same hash and same population = a repeat
    period=0
    if [ -n "${seen[$hash]+x}" ] && [ "${seen[$hash]#*:}" = "$pop" ]; then 
        period=$((gen - ${seen[$hash]%%:*}))
    fi 
    seen[$hash]="$gen:$pop"
            
}

# The display 

build_status() {
    local s=""
    [ "$paused" = true ] && s="     PAUSED"
    [ -n "$pnote" ] && s+="     [$pnote]"
    printf -v STATUS '\033[1;1H\033[KGeneration %d  Population %d   Delay %dms      Grid %dx%d%s' \
        "$gen" "$pop" "$delay" "$W" "$H" "$s"
}

draw_footer() {
    printf '\033[%d;1H\033[K%s' $((H + 2)) "space pause n step +/- speed r random c clear p pattern s save q quit"
    printf '\033[%d;1H\033[K%s' $((H + 3)) "$msg"
}

full_draw() {
    local x y row seq out=$'\033[2J'
    for ((y = 0; y < H; y++)); do 
        row=""
        for ((x = 0; x < W; x++)); do 
            if [ -n "${live[$x,$y]}" ]; then
                row+="$ON"
            else
                row+="$OFF"
            fi 
        done 
        printf -v seq '\033[%d;1H' $((y + 2))
        out+="$seq$row"
    done 
    build_status
    printf '%s%s' "$out" "$STATUS"
    draw_footer
}

auto_size() {
    local s rows cols 
    s=$(stty size < /dev/tty 2> /dev/null)
    read -r rows cols <<< "${s:-24 80}"
    [ "$W" -gt 0 ] || W=$(((cols - 1) / 2))
    [ "$H" -gt 0 ] || H=$((rows - 4))
    (( W > 80 )) && W=80
    (( H > 40 )) && H=80
}

set_delay() {
    (( delay < 1 )) && delay=1
    (( delay > 3000 )) && delay=3000
    printf -v dsec '%d.%03d' $((delay / 1000)) $((delay % 1000))
}

save_pattern() {
    local k x y row name minx=999999 miny=999999 maxx=-1 maxy=-1

    if [ "${#live[@]}" -eq 0 ]; then 
        msg="Nothing to save"
        return 
    fi 

    for k in "${!live[@]}"; do 
        x=${k%,*}
        y=${k#*,}
        (( x < minx )) && minx=$x
        (( x > maxx )) && maxx=$x
        (( y < miny )) && miny=$y 
        (( y > maxy )) && maxy=$y 
    done 

    printf -v name 'life-%(%H%M%S)T.cells' -1 
    {
        echo "!Saved from life.sh at generation $gen"
        for ((y = miny; y <= maxy; y++)); do 
            row=""
            for ((x = minx; x <= maxx; x++)); do 
                if [ -n "${live[$x,$y]}" ]; then row+="O"; else row+="."; fi 
            done 
            echo "$row"
        done 
    } > "$name"
    msg="Saved $name"
}

cleanup() {
    if [ "$ui" = true ]; then 
        tput rmcup 2> /dev/null
        tput cnorm 2> /dev/null
        [ -n "$saved_tty" ] && stty "$saved_tty" 2> /dev/null
        echo "Generation $gen, population $pop"
    fi 
}

do_step() {
    draw=true
    step
    pnote=""
    if (( pop == 0 )); then
        pnote="extinct"
        paused=true 
        msg="Everything died. Pressr, c or p to start again."
    elif (( period == 1 )); then 
        pnote="stable"
        paused=true
        msg="Nothing changes any more. Press r, c or p to start again."
    elif (( period > 1 )); then 
        pnote="repeats every $period"
    fi 
    build_status
    printf '%s%s' "$frame" "$STATUS"
    draw_footer
}

new_world() {
    reset_world
    paused=false
    msg=""


run_ui() {
    local key rc nxt 

    ui=true
    saved_tty=$(stty -g 2> /dev/null)
    stty -echo 2> /dev/null
    tput smcup
    tput civis
    trap cleanup EXIT
    trap 'exit 130' INT TERM 

    set_delay
    full_draw

    while true; do 
        if [ "$paused" = true ]; then 
            IFS= read -rsn1 key || break 
        else 
            IFS= read -rsn1 -t "$dsec" key 
            rc=$?
            if (( rc > 128 )); then 
                key=""
            elif (( rc != 0 )); then 
                break 
            fi 
        fi 

        [ -n "$key" ] && msg=""

        case "$key" in 
            q | Q) break ;;
                ' ')
                    if [ "$paused" = true ]; then paused=false; else paused=true; fi 
                    build_status
                    printf '%s' "$STATUS"
                    draw_footer
                    ;;
                n | .)
                    [ "$paused" = true ] && do_step
                    ;;
                + | =)
                    delay=$((delay * 2 / 3))
                    set_delay
                    build_status
                    printf '%s' "$STATUS"
                    ;;
                - | _)
                    delay=$((delay * 3 / 2 + 5))
                    set_delay
                    build_status
                    printf '%s' "$STATUS"
                    ;;
                r | R)
                    new_world
                    randomize "${density:-25}"
                    mark_start
                    full_draw
                    ;;
                c | C)
                    new_world
                    mark_start
                    msg="Cleared. Press p for a pattern or r for random."
                    full_draw
                    ;;
                p | P)
                    nxt="${PNAMES[pidx]}"
                    pidx=$(((pidx + 1) % ${#PNAMES[@]}))
                    new_world
                    if load_named "$nxt"; then 
                        msg="Pattern: $nxt"
                    else 
                        msg="$PERR"
                    fi 
                    mark_start
                    full_draw
                    ;;
                s | S)
                    save_pattern
                    draw_footer
                    ;;
                '')
                    [ "$paused" = false ] && do_step
                    ;;
        esac

        if (( maxgen > 0 && gen >= maxgen )); then 
            break 
        fi 
    done 
}

run_quiet() {
    local limit=$maxgen
    (( limit > 0 )) || limit=2000

    while (( gen < limit )); do 
        step 
        if (( pop == 0 )); then 
            echo "Extinct at generation $gen"
            return 
        fi 
        if (( period == 1 )); then 
            echo "Still life: nothing changes (found at generation $gen, population $pop)"
            return 
        fi 
        if (( period > 1 )); then 
            echo "Repeats every $period generations (found at generation $gen, population $pop)"
            return 
        fi 
    done 
    echo "Stopped at generation $gen, population $pop"
}

# Main

while getopts "p:f:r:w:h:s:g:eaql" opt; do 
    case "$opt" in 
        p) pattern="$OPTARG" ;;
        f) file="$OPTARG" ;;
        r) [[ "$OPTARG" =~ ^[0-9]+$ ]] && (( OPTARG <= 100 )) || die "-r must be a number from 0 to 100"; density="$OPTARG" ;;
        w) [[ "$OPTARG" =~ ^[0-9]+$ ]] && (( OPTARG >= 5 && OPTARG <= 200 )) || die "-w must be from 5 to 200"; W="$OPTARG" ;;
        h) [[ "$OPTARG" =~ ^[0-9]+$ ]] && (( OPTARG >= 5 && OPTARG <= 200 )) || die "-h must be from 5 to 200"; H="$OPTARG" ;;
        s) [[ "$OPTARG" =~ ^[0-9]+$ ]] || die "-s must be a number of milliseconds"; delay="$OPTARG" ;;
        g) [[ "$OPTARG" =~ ^[0-9]+$ ]] || die "-g must be a number"; maxgen="$OPTARG" ;;
        e) wrap=false ;;
        a) ascii=true ;;
        q) quiet=true ;;
        l)
            echo "Built-in patterns: ${PNAMES[*]}"
            exit 0
            ;;
        *) usage ;;
    esac 
done 
shift $((OPTIND - 1))

if [ "$ascii" = true ]; then 
    ON="##"
    OFF=" "
fi 

if [ "$quiet" = true ]; then 
    [ "$W" -gt 0 ] || W=40
    [ "$H" -gt 0 ] || H=20 
    [ -n "$pattern$file" ] || [ "$density" -gt 0 ] || die "-q needs -p, -f or -r"
else 
    { [ -t 0 ] && [ -t 1 ]; } || die "this needs an interactive terminal (use -q for a text-only run)"
    auto_size
    if (( W < 5 || H < 5 )); then 
        die "the terminal is too small (grid ${W}x${H}); enlarge it or choose -w and -h"
    fi 
    [ -n "$pattern$file" ] || [ "$density" -gt 0 ] || density=25
fi 

reset_world

if [ -n "$pattern" ]; then 
    load_named "$pattern" || die "$PERR"
elif [ -n "$file" ]; then 
    load_file "$file" || "$PERR"
fi 
[ "$density" -gt 0 ] && randomize "$density"
mark_start

if [ "$quiet" = true ]; then 
    run_quiet
else
    run_ui
fi 
}