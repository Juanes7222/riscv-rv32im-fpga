#!/usr/bin/env bash

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    printf 'Activate the environment with source scripts/project-env.sh\n' >&2
    exit 2
fi

rv32im_activate() {
    local repo tool_path
    repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P) || return 1
    if [[ ! -r $repo/.venv/bin/activate || ! -s $repo/build/bootstrap/tool-path ]]; then
        printf 'Run bash setup.sh from the repository first.\n' >&2
        return 1
    fi
    source "$repo/.venv/bin/activate" || return 1
    IFS= read -r tool_path < "$repo/build/bootstrap/tool-path" || return 1
    export PATH="$VIRTUAL_ENV/bin:$tool_path:$_OLD_VIRTUAL_PATH"
}

rv32im_activate
