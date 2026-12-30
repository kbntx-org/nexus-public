# shellcheck shell=bash
# Usage: with VAULT_ADDR and VAULT_TOKEN set, source tools/load-atlantis-env.sh
# Sourced from bash or zsh, so it sets no shell options and leaves nothing but the variables behind.

load_atlantis_env() {
  local secret exports

  if [ -z "${VAULT_ADDR:-}" ] || [ -z "${VAULT_TOKEN:-}" ]; then
    echo "VAULT_ADDR and VAULT_TOKEN must be set" >&2
    return 1
  fi

  # The token goes through stdin, so it never appears on a command line.
  secret="$(printf 'X-Vault-Token: %s' "$VAULT_TOKEN" \
    | curl --silent --show-error --fail --header @- "${VAULT_ADDR%/}/v1/platform/data/atlantis")" || return 1

  exports="$(printf '%s' "$secret" \
    | yq --input-format json --output-format yaml --unwrapScalar \
      '.data.data | to_entries | .[] | select(.key | test("^[A-Za-z_][A-Za-z0-9_]*$")) | "export " + .key + "=" + (.value | to_string | @sh)')" || return 1

  if [ -z "$exports" ]; then
    echo "No variables found in platform/atlantis" >&2
    return 1
  fi

  eval "$exports"
  echo "Loaded the variables of platform/atlantis." >&2
}

if load_atlantis_env; then
  unset -f load_atlantis_env
else
  unset -f load_atlantis_env
  false
fi
