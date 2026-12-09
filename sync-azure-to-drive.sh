#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf '%s\n' \
    'Usage: bash sync-azure-to-drive.sh [--dry-run | --apply]' \
    'Required environment variables: AZURE_STORAGE_ACCOUNT, AZURE_CONTAINER,' \
    'AZURE_KEY_VAULT_NAME, AZURE_STORAGE_KEY_SECRET_NAME,' \
    'GOOGLE_DRIVE_REMOTE, GOOGLE_DRIVE_FOLDER.' \
    'Optional: AZURE_MANAGED_IDENTITY_CLIENT_ID for a user-assigned identity.' \
    'Defaults to --dry-run. --apply can overwrite and delete Drive files.'
}

mode="${1:---dry-run}"
if (( $# > 1 )); then
  usage >&2
  exit 2
fi
case "$mode" in
  --dry-run|--apply) ;;
  --help|-h) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac

: "${AZURE_STORAGE_ACCOUNT:?Set AZURE_STORAGE_ACCOUNT}"
: "${AZURE_CONTAINER:?Set AZURE_CONTAINER}"
: "${AZURE_KEY_VAULT_NAME:?Set AZURE_KEY_VAULT_NAME}"
: "${AZURE_STORAGE_KEY_SECRET_NAME:?Set AZURE_STORAGE_KEY_SECRET_NAME}"
: "${GOOGLE_DRIVE_REMOTE:?Set GOOGLE_DRIVE_REMOTE}"
: "${GOOGLE_DRIVE_FOLDER:?Set GOOGLE_DRIVE_FOLDER to a dedicated folder}"

for dependency in az rclone; do
  if ! command -v "$dependency" >/dev/null 2>&1; then
    echo "Error: $dependency is not installed or not on PATH." >&2
    exit 1
  fi
done
if [[ ! "$AZURE_STORAGE_ACCOUNT" =~ ^[a-z0-9]{3,24}$ ]]; then
  echo 'Error: invalid Azure storage account name.' >&2
  exit 2
fi
if [[ ! "$AZURE_CONTAINER" =~ ^[a-z0-9]([a-z0-9-]{1,61}[a-z0-9])$ || "$AZURE_CONTAINER" == *--* ]]; then
  echo 'Error: invalid Azure container name.' >&2
  exit 2
fi
if [[ ! "$GOOGLE_DRIVE_REMOTE" =~ ^[a-zA-Z0-9_-]+$ ]]; then
  echo 'Error: GOOGLE_DRIVE_REMOTE must be a named rclone remote without a colon.' >&2
  exit 2
fi
case "/$GOOGLE_DRIVE_FOLDER/" in
  *'//'*|*/./*|*/../*)
    echo 'Error: use a non-root Drive folder without empty, . or .. path segments.' >&2
    exit 2
    ;;
esac

source_path=":azureblob:$AZURE_CONTAINER"
destination_path="$GOOGLE_DRIVE_REMOTE:$GOOGLE_DRIVE_FOLDER"
azure_options=(--azureblob-account "$AZURE_STORAGE_ACCOUNT" --azureblob-env-auth=false)

identity_options=(--identity --allow-no-subscriptions --output none)
if [[ -n "${AZURE_MANAGED_IDENTITY_CLIENT_ID:-}" ]]; then
  identity_options+=(--client-id "$AZURE_MANAGED_IDENTITY_CLIENT_ID")
fi
echo 'Signing in with the Azure managed identity...'
az login "${identity_options[@]}"

echo 'Retrieving the Azure storage key from Key Vault...'
if ! storage_key=$(az keyvault secret show \
  --vault-name "$AZURE_KEY_VAULT_NAME" \
  --name "$AZURE_STORAGE_KEY_SECRET_NAME" \
  --query value --output tsv); then
  echo 'Error: failed to retrieve the storage key from Key Vault.' >&2
  exit 1
fi
if [[ -z "$storage_key" ]]; then
  echo 'Error: the Key Vault storage key secret is empty.' >&2
  exit 1
fi
export RCLONE_AZUREBLOB_KEY="$storage_key"
unset storage_key

echo "Checking source container $AZURE_STORAGE_ACCOUNT/$AZURE_CONTAINER..."
rclone lsf "$source_path" "${azure_options[@]}" --max-depth 1 >/dev/null

echo "Mirroring $AZURE_STORAGE_ACCOUNT/$AZURE_CONTAINER to $destination_path ($mode)."
options=(--delete-after --verbose "${azure_options[@]}")
if [[ "$mode" == --dry-run ]]; then
  options+=(--dry-run)
fi
rclone sync "$source_path" "$destination_path" "${options[@]}"
