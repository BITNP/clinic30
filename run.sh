#!/usr/bin/env bash
set -euo pipefail

session=clinic
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
root=${CLINIC_ROOT:-$root}
backend=$root/clinic-backend
admin=$root/clinic_admin_frontend
dingtalk=$root/clinic_dingtalk_frontend
guest_test=$root/clinic_guest_test_frontend
multimeter=$root/multimeter

open_session() {
    if [[ -t 0 && -t 1 ]]; then
        if [[ -n ${TMUX:-} ]]; then
            tmux switch-client -t "=$session"
        else
            tmux attach-session -t "=$session"
        fi
    fi
}

run_in_pane() {
    tmux send-keys -t "$1" -l -- "$2"
    tmux send-keys -t "$1" Enter
}

split_with_lazygit() {
    local upper=$1 directory=$2 lower
    lower=$(tmux split-window -d -v -l 35% -t "$upper" -c "$directory" -P -F '#{pane_id}')
    run_in_pane "$lower" lazygit
}

new_project_window() {
    local name=$1 directory=$2 command=$3 git_directory=${4:-$2} upper
    upper=$(tmux new-window -d -t "$session_id:" -n "$name" -c "$directory" -P -F '#{pane_id}')
    split_with_lazygit "$upper" "$git_directory"
    run_in_pane "$upper" "$command"
}

if tmux has-session -t "=$session" 2>/dev/null; then
    open_session
    exit
fi

for directory in "$backend" "$admin" "$dingtalk" "$guest_test" "$multimeter"; do
    if [[ ! -d $directory ]]; then
        printf 'Missing project directory: %s\n' "$directory" >&2
        exit 1
    fi
done

for binary_dir in "$multimeter" "$multimeter/target/debug" "$multimeter/target/release"; do
    if [[ -x $binary_dir/multimeter ]]; then
        break
    fi
done
if [[ ! -x $binary_dir/multimeter ]]; then
    printf 'Multimeter executable missing. Run cargo build in %s first.\n' "$multimeter" >&2
    exit 1
fi

if ! session_info=$(tmux new-session -d -s "$session" -n pi -c "$root" \
    -P -F '#{session_id} #{pane_id}'); then
    # Another invocation may have created the session while we checked paths.
    tmux has-session -t "=$session" 2>/dev/null || exit 1
    open_session
    exit
fi
read -r session_id pi_pane <<< "$session_info"

trap 'tmux kill-session -t "$session_id"' EXIT
tmux set-option -t "$session_id" base-index 0
tmux move-window -r -t "$session_id"
run_in_pane "$pi_pane" pi

new_project_window backend "$backend" './scripts/dev.sh'
new_project_window admin "$admin" 'pnpm dev'
new_project_window dingtalk "$dingtalk" 'pnpm dev'
new_project_window guest-test "$guest_test" 'pnpm dev'
new_project_window multimeter "$binary_dir" 'sudo ./multimeter' "$multimeter"

rainfrog_pane=$(tmux new-window -d -t "$session_id:" -n rainfrog -c "$root" -P -F '#{pane_id}')
run_in_pane "$rainfrog_pane" rainfrog

trap - EXIT
open_session
