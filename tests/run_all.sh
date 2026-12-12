#!/usr/bin/env bash
# Runs every automated test and exits non-zero if any of them fail.
#
#   GODOT=/path/to/godot tests/run_all.sh
#
# Headless physics runs in real time, so the drive scenarios run in parallel.
# The garage test needs a display: it runs under xvfb-run when that's installed
# (or directly if $DISPLAY is set), and is skipped otherwise.
# Logs (one per test) and the garage screenshots go to $LOG_DIR, or
# $TEST_OUTPUT_DIR (set by CI), or a new temp folder.

set -u
cd "$(dirname "$0")/.."

GODOT="${GODOT:-godot}"
if ! command -v "$GODOT" >/dev/null 2>&1; then
	echo "Godot not found: set GODOT=/path/to/godot" >&2
	exit 2
fi
LOG_DIR="${LOG_DIR:-${TEST_OUTPUT_DIR:-$(mktemp -d -t bodgeworks-tests.XXXXXX)}}"
mkdir -p "$LOG_DIR"
LOG_DIR="$(cd "$LOG_DIR" && pwd)" # absolute, so Godot can save screenshots there
TIMEOUT="${TEST_TIMEOUT:-180}" # seconds per test, so a hang counts as a failure

DRIVE_SCENARIOS=(
	"buggy straight"
	"plate_deck straight"
	"buggy turn"
	"buggy arrows"
	"buggy pond"
	"buggy pyramid"
	"amphibian pond"
	"amphibian ramp"
	"amphibian swim"
	"forklift push"
	"amphibian power"
	"buggy airprop"
	"buggy battery"
	"buggy_battery battery"
	"drone_wd hover"
	"drone drone"
	"button_sled hold"
	"winged_buggy jump"
	"plane fly"
	"plane bank"
	"plane climb"
	"submarine swim"
	"submarine launch"
	"submarine dive"
	"submarine reverse"
	"helicopter lift"
	"helicopter move"
	"helicopter steady"
	"tail_rotor_buggy tail"
	"tail_rotor_wired tailbutton"
	"middle_prop_buggy middle"
	"hopper hop"
	"hopper kick"
	"crane winch"
	"grapple_buggy grapple"
	"tipper tip"
	"tipper flip"
	"buggy flip"
	"tractor detach"
	"grabber_buggy grab"
	"farm_tractor straight"
	"farm_tractor turn"
	"farm_tractor drag"
	"big_wheel_buggy step"
	"buggy step"
	"mixed_wheel_buggy turn"
	"dumper straight"
	"dumper turn"
	"dumper tip"
	"claw_truck claw"
	"claw_truck straight"
	"motorbike bike"
	"motorbike turn"
)

# The island (world/island.tscn): every starter blueprint has to get about.
# "reach" = drive from Spawn to the beach; "move" = fly / sail 5 m; see tests/island_test.gd.
ISLAND_SCENARIOS=(
	"buggy reach"
	"amphibian swim"
	"plane reach"
	"hopper reach"
	"crane reach"
	"grapple_buggy reach"
	"drone move"
	"helicopter move"
	"submarine move"
	"submarine dive"
	"buggy climb"
	"buggy props"
	"buggy farm"
	"buggy hay"
	"buggy lighthouse"
	"buggy ball"
	"buggy race"
	"tractor race"
	"tractor reach"
	"tractor haul"
	"tractor river"
	"dumper reach"
	"buggy charge"
	"claw_truck reach"
	"claw_truck fish"
)

names=()
pids=()

# run <name> <godot args...>: starts one test in the background.
run() {
	local name="$1"
	shift
	timeout "$TIMEOUT" "$@" >"$LOG_DIR/$name.log" 2>&1 &
	names+=("$name")
	pids+=($!)
}

start=$(date +%s)
echo "Logs: $LOG_DIR"
echo "Importing assets..."
if ! "$GODOT" --headless --path . --import >"$LOG_DIR/import.log" 2>&1; then
	echo "FAIL  import (see $LOG_DIR/import.log)"
	exit 1
fi

for s in "${DRIVE_SCENARIOS[@]}"; do
	# shellcheck disable=SC2086 # split "vehicle scenario" into two args
	run "drive_${s// /_}" "$GODOT" --headless --path . --script res://tests/drive_test.gd -- $s
done
for s in "${ISLAND_SCENARIOS[@]}"; do
	# shellcheck disable=SC2086
	run "island_${s// /_}" "$GODOT" --headless --path . --script res://tests/island_test.gd -- $s
done
# A buggy with a Battery part: the charger fills its bigger battery too.
run island_buggy_battery_charge "$GODOT" --headless --path . --script res://tests/island_test.gd -- res://tests/blueprints/buggy_battery.json charge
run island_grabber_buggy_fleet "$GODOT" --headless --path . --script res://tests/island_test.gd -- res://tests/blueprints/grabber_buggy.json fleet
run grid "$GODOT" --headless --path . --script res://tests/grid_test.gd
run graph "$GODOT" --headless --path . --script res://tests/graph_test.gd
run input "$GODOT" --headless --path . --script res://tests/input_test.gd
run kit "$GODOT" --headless --path . --script res://tests/kit_test.gd
run props "$GODOT" --headless --path . --script res://tests/props_test.gd
run allocator "$GODOT" --headless --path . --script res://tests/allocator_test.gd
run creative "$GODOT" --headless --path . --script res://tests/creative_test.gd
run playground "$GODOT" --headless --path . --script res://tests/playground_test.gd
run mission_forklift "$GODOT" --headless --path . --script res://tests/mission_test.gd -- res://tests/blueprints/forklift.json
run mission_carrier "$GODOT" --headless --path . --script res://tests/mission_test.gd -- res://tests/blueprints/carrier.json carry

garage_cmd=("$GODOT" --path . --rendering-method gl_compatibility --resolution 1280x720 --script res://tests/garage_test.gd -- "$LOG_DIR")
skipped=()
if command -v xvfb-run >/dev/null 2>&1; then
	run garage xvfb-run -a -s "-screen 0 1280x720x24" "${garage_cmd[@]}"
elif [ -n "${DISPLAY:-}" ]; then
	run garage "${garage_cmd[@]}"
else
	skipped+=(garage)
fi

failed=0
for i in "${!pids[@]}"; do
	name="${names[$i]}"
	log="$LOG_DIR/$name.log"
	wait "${pids[$i]}"
	code=$?
	why=""
	if [ "$code" -eq 124 ]; then
		why="timed out after ${TIMEOUT}s"
	elif [ "$code" -ne 0 ]; then
		why="exit code $code"
	elif grep -qE "SCRIPT ERROR|Parse Error" "$log"; then
		# A runtime script error stops that function but not Godot, so catch it here.
		why="script error"
	elif ! grep -q "^RESULT .*PASS" "$log"; then
		why="no PASS result"
	fi
	if [ -z "$why" ]; then
		printf "PASS  %-24s %s\n" "$name" "$(grep -m1 '^RESULT' "$log" | cut -c1-90)"
	else
		failed=$((failed + 1))
		printf "FAIL  %-24s %s (log: %s)\n" "$name" "$why" "$log"
		grep -E "  FAIL  |^RESULT|SCRIPT ERROR|ERROR:" "$log" | head -n 10 | sed 's/^/        /'
	fi
done
for name in "${skipped[@]}"; do
	printf "SKIP  %-24s no xvfb-run and no \$DISPLAY\n" "$name"
done

total=${#pids[@]}
echo
echo "$((total - failed))/$total passed, ${#skipped[@]} skipped, in $(($(date +%s) - start))s"
[ "$failed" -eq 0 ]
