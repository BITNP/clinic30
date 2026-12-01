#!/usr/bin/env bash
# Load workspace configuration from .env and expose small helpers.
# Intended to be sourced:  source ./env.sh && load_env
#
# Parsing is deliberately literal: KEY=VALUE lines are exported as-is, with no
# eval and no command substitution, so a .env file cannot execute code.

clinic_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
clinic_env_file=${CLINIC_ENV_FILE:-$clinic_root/.env}

# load_env [FILE]: export KEY=VALUE lines from FILE, defaulting to .env.
# Accepts blank lines, # comments, an optional `export ` prefix, and strips one
# pair of surrounding quotes. A leading ~/ is expanded to $HOME.
load_env() {
	local file=${1:-$clinic_env_file} line key value
	if [[ ! -f $file ]]; then
		printf 'Missing configuration file: %s\n' "$file" >&2
		printf 'Copy .env.example to .env and fill it in first.\n' >&2
		return 1
	fi
	while IFS= read -r line || [[ -n $line ]]; do
		line=${line%$'\r'}
		[[ $line =~ ^[[:space:]]*(#|$) ]] && continue
		[[ $line =~ ^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]] || continue
		key=${BASH_REMATCH[2]}
		value=${BASH_REMATCH[3]}
		if [[ $value =~ ^\"(.*)\"$ || $value =~ ^\'(.*)\'$ ]]; then
			value=${BASH_REMATCH[1]}
		fi
		value=${value/#\~\//$HOME/}
		export "$key=$value"
	done <"$file"
}

# require_env NAME...: report every unset variable and fail when any is missing.
require_env() {
	local missing=0 name
	for name in "$@"; do
		if [[ -z ${!name:-} ]]; then
			printf 'Missing %s in %s\n' "$name" "$clinic_env_file" >&2
			missing=1
		fi
	done
	return "$missing"
}
