#!/usr/bin/env bash
# Checks a Snippe API key with read-only calls. Moves no money and saves nothing.
# Usage: bash scripts/check-snippe.sh   (then paste the key and press Enter)
set -uo pipefail

read -rsp 'Paste your Snippe API key, then press Enter: ' key
echo
if [[ -z $key ]]; then
  echo 'No key received. Run the script again and paste the key at the prompt.'
  exit 1
fi
echo "Received ${#key} characters."
if [[ ! $key =~ ^snp_[A-Za-z0-9_-]+$ ]]; then
  echo 'BAD FORMAT: it must start with snp_ and have no spaces, dots or quotes.'
  exit 1
fi

failed=0
check() { # label, path, HTTP status that means success
  local out code body
  out=$(curl -s -m 20 -w '\n%{http_code}' \
    -H @<(printf 'Authorization: Bearer %s' "$key") "https://api.snippe.sh/v1/$2")
  code=${out##*$'\n'}
  body=${out%$'\n'*}
  if [[ $code == "$3" ]]; then
    echo "OK    $1"
  else
    failed=1
    echo "FAIL  $1 (HTTP $code) ${body:0:200}"
  fi
}

# 404 = the key was accepted; that payment does not exist.
check 'payments (collection)' 'payments/connection-test' 404
check 'withdrawals (disbursement)' 'payouts?limit=1' 200

show() { # label, path: prints the reply (balances and fees only)
  echo "$1: $(curl -s -m 20 \
    -H @<(printf 'Authorization: Bearer %s' "$key") "https://api.snippe.sh/v1/$2" | head -c 500)"
}

if ((failed)); then exit 1; fi
echo 'Snippe accepted this key.'
echo
show 'Snippe balance' 'payments/balance'
show 'Cost of a 5,000 withdrawal' 'payouts/fee?amount=5000'
show 'Cost of a 6,000 withdrawal' 'payouts/fee?amount=6000'
