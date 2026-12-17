#!/usr/bin/env bash
# Read fixture arguments separately from the hook's stdin. No shell evaluation.
while IFS= read -r count; do
  [[ $count =~ ^[0-9]+$ ]] || exit 1
  fields=()
  for ((i=0; i<count; i++)); do
    IFS= read -r field || exit 1
    fields+=("$field")
  done
  (
    script=${fields[0]}
    set --
    for ((i=1; i<count && ${#fields[i]}; i++)); do
      set -- "$@" "${fields[i]}"
    done
    for ((i++; i<count; i++)); do
      export "${fields[i]}"
    done
    . "$script" "$@"
  ) <input >output 2>error
  printf '%s\n' "$?"
done
