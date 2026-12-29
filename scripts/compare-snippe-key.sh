#!/usr/bin/env bash
# Compares a Snippe key with the digest Supabase shows for SNIPPE_API_KEY.
# Usage: bash scripts/compare-snippe-key.sh <digest, or its first 12+ characters>
set -uo pipefail
want=${1:?Give the SNIPPE_API_KEY digest shown by Supabase}
((${#want} >= 12)) || { echo 'Give at least 12 characters of the digest.'; exit 1; }
read -rsp 'Paste your Snippe API key, then press Enter: ' key
echo
[[ -n $key ]] || { echo 'No key received.'; exit 1; }
echo "Received ${#key} characters."
try() { # description, exact text
  local got
  got=$(printf %s "$2" | sha256sum | cut -d' ' -f1)
  [[ $got == "$want"* ]] && { echo "MATCH: Supabase holds $1."; exit 0; }
}
nl=$'\n'
try 'exactly this key' "$key"
try 'this key plus a line break at the end' "$key$nl"
try 'this key plus a Windows line break at the end' "$key"$'\r\n'
try 'this key plus a space at the end' "$key "
try 'this key with a space before it' " $key"
try 'this key with a line break before it' "$nl$key"
try 'this key in double quotes' "\"$key\""
try 'this key in single quotes' "'$key'"
try 'this key with Bearer before it' "Bearer $key"
try 'this key with SNIPPE_API_KEY= before it' "SNIPPE_API_KEY=$key"
try 'this key with a hidden zero-width space at the end' "$key"$'\u200b'
try 'this key with a hidden zero-width space before it' $'\u200b'"$key"
try 'this key with a hidden byte-order mark before it' $'\ufeff'"$key"
echo 'NO MATCH: Supabase holds different text from the key you pasted.'
exit 1
