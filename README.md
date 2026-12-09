# Azure Blob to Google Drive mirror

This script mirrors one Azure Blob container into a dedicated Google Drive
folder using [rclone](https://rclone.org/). It runs once; use an Azure Container Apps
Job to schedule recurring runs.

**Warning:** `--apply` overwrites changed files and deletes destination files
that are absent from the container. Use a dedicated Drive folder, not a folder
containing unrelated files or Google Docs. An empty source container can empty
the destination. This is a mirror, not a backup.

## Publish the image

Push this project to GitHub with `main` as the default branch. Under **Actions**,
run **Publish container image**, or push a change to the files listed in the
workflow. The workflow publishes a Linux amd64 image to
`ghcr.io/<lowercase-owner>/azure-drive-sync` using `GITHUB_TOKEN`, with both
`latest` and `sha-<commit>` tags. Check repository Actions permissions if the
workflow cannot publish. New packages are private by default.

For a private package, configure the Container Apps Job's registry credentials
with a GitHub username and a classic personal access token with `read:packages`
and access to the package. Store the token as a Container Apps secret. Use the
commit-specific image tag in the job and update it after publishing changes.
The image contains no storage keys or Google credentials.

## Azure authentication

1. Store the storage account **access key value** as a secret in Azure Key
   Vault. The storage account must allow Shared Key access. Update the secret
   when you rotate the account key; the script reads its latest version on each
   run.
2. Enable a managed identity on the Container Apps Job and grant it
   **Key Vault Secrets User** on the vault when using Azure RBAC, or secret
   **Get** permission when using legacy access policies. Allow time for access
   changes to propagate. The job must be able to reach Key Vault and Blob
   Storage.
3. Configure these job environment variables:

   ```text
   AZURE_STORAGE_ACCOUNT=yourstorageaccount
   AZURE_CONTAINER=your-container
   AZURE_KEY_VAULT_NAME=your-key-vault
   AZURE_STORAGE_KEY_SECRET_NAME=storage-account-key
   GOOGLE_DRIVE_REMOTE=gdrive
   GOOGLE_DRIVE_FOLDER=azure-blob-mirror
   ```

   For a user-assigned identity, also set
   `AZURE_MANAGED_IDENTITY_CLIENT_ID` to its client ID. Otherwise the script
   uses the system-assigned identity.

The key is passed to rclone through its environment, not as a command-line
argument. A storage account key grants broad access to the account, not just
the container. Protect both the Key Vault secret and job execution permissions.
Direct managed-identity Blob access is a less privileged alternative, but this
script uses the requested account-key method.

## Google Drive authentication

1. In Google Cloud, enable the Drive API and create your own **Desktop app**
   OAuth client. Configure the consent screen and add your account as a test
   user if needed. Rclone's shared client ID is being retired.
2. Run `rclone config` in a trusted environment, create a Drive remote named
   `gdrive`, enter your client ID and secret, and select the `drive` scope for
   an existing folder. This scope grants broad Drive access. Sign in as the
   Drive owner and approve access. For a headless setup, follow
   [rclone's remote authorization instructions](https://rclone.org/remote_setup/).
3. Copy the resulting configuration securely to a dedicated **classic Azure
   Files** share as `rclone.conf`. Do not commit it, put it in the image, or
   include it in logs. It contains OAuth credentials and refresh tokens.
4. Add the share as storage in the Container Apps environment and mount it
   **read-write at `/config`** in the job. The image sets
   `RCLONE_CONFIG=/config/rclone.conf`; rclone must be able to update it when
   tokens refresh. Restrict access to the share and its backups.
5. Create a dedicated, unambiguous Drive folder named by `GOOGLE_DRIVE_FOLDER`.
   Review Google's OAuth consent publishing status: external apps in testing
   can have short-lived refresh tokens. Monitor failures and reauthorize when
   necessary.

## Run

The image defaults to `--dry-run`. Start the job manually and review its logs.
After reviewing the output, set the container's **arguments** to `--apply` for
scheduled runs. The script can also be run on an Azure host with Bash, Azure CLI
and rclone installed:

```bash
bash sync-azure-to-drive.sh
```

After reviewing the output, apply the mirror:

```bash
bash sync-azure-to-drive.sh --apply
```

Use the same environment variables and rclone configuration for scheduled
runs. Prevent overlapping runs in the scheduler. Monitor the exit status and
logs: a failed run may have already copied or overwritten some files. Rclone
does not delete destination files when it encounters errors during sync.

Rclone's Drive backend can represent Google Docs as exported files, and Drive
allows duplicate names that rclone sync does not fully handle. Keep the mirror
folder dedicated to this script. Archived Azure blobs must be rehydrated before
they can be read. The mirror copies file contents, not all Azure metadata;
storage transactions and outbound traffic may incur charges.
