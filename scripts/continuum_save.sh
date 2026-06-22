#!/usr/bin/env bash

CURRENT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

source "$CURRENT_DIR/helpers.sh"
source "$CURRENT_DIR/variables.sh"
source "$CURRENT_DIR/shared.sh"

supported_tmux_version_ok() {
	"$CURRENT_DIR/check_tmux_version.sh" "$SUPPORTED_VERSION"
}

get_interval() {
	get_tmux_option "$auto_save_interval_option" "$auto_save_interval_default"
}

auto_save_not_disabled() {
	[ "$(get_interval)" -gt 0 ]
}

enough_time_since_last_run_passed() {
	local last_saved_timestamp="$(get_tmux_option "$last_auto_save_option" "0")"
	local interval_minutes="$(get_interval)"
	local interval_seconds="$((interval_minutes * 60))"
	local next_run="$((last_saved_timestamp + $interval_seconds))"
	[ "$(current_timestamp)" -ge "$next_run" ]
}

in_boot_grace_window() {
	local auto_restore_value
	auto_restore_value="$(get_tmux_option "$auto_restore_option" "$auto_restore_default")"
	[ "$auto_restore_value" != "on" ] && return 1

	local start_time
	start_time="$(tmux display-message -p -F '#{start_time}' 2>/dev/null)"
	[ -z "$start_time" ] && return 1

	local restore_max_delay
	restore_max_delay="$(get_tmux_option "$auto_restore_max_delay_option" "${auto_restore_max_delay_default}")"
	local boot_window=$((restore_max_delay + 30))
	local uptime=$(($(current_timestamp) - start_time))

	[ "$uptime" -lt "$boot_window" ]
}

fetch_and_run_tmux_resurrect_save_script() {
	local resurrect_save_script_path="$(get_tmux_option "$resurrect_save_path_option" "")"
	if [ -n "$resurrect_save_script_path" ]; then
		if "$resurrect_save_script_path" "quiet" >/dev/null 2>&1; then
			set_last_save_timestamp
		fi
	fi
}

acquire_lock() {
	# Sometimes tmux starts multiple saves in parallel. We want only one
	# save to be running, otherwise we can get corrupted saved state.
	local lockdir="${TMPDIR:-/tmp}/tmux-continuum-$(current_tmux_server_pid)-lock"
	local pidfile="$lockdir/pid"
	local lock_pid

	if mkdir "$lockdir" 2>/dev/null; then
		echo "$$" > "$pidfile"
		trap "rm -rf '$lockdir'" EXIT INT TERM
		return 0
	fi

	if [ -r "$pidfile" ]; then
		lock_pid="$(cat "$pidfile" 2>/dev/null)"
		if [ -n "$lock_pid" ] && ! kill -0 "$lock_pid" 2>/dev/null; then
			rm -rf "$lockdir"
			if mkdir "$lockdir" 2>/dev/null; then
				echo "$$" > "$pidfile"
				trap "rm -rf '$lockdir'" EXIT INT TERM
				return 0
			fi
		fi
	fi

	return 1
}

main() {
	if supported_tmux_version_ok && auto_save_not_disabled && ! in_boot_grace_window && enough_time_since_last_run_passed && acquire_lock; then
		fetch_and_run_tmux_resurrect_save_script
	fi
}
main "$@"
