FROM rclone/rclone:1.73.0 AS rclone

FROM mcr.microsoft.com/azure-cli:2.94.1-azurelinux3.0
COPY --from=rclone /usr/local/bin/rclone /usr/local/bin/rclone
COPY sync-azure-to-drive.sh /app/sync-azure-to-drive.sh

ENV AZURE_CONFIG_DIR=/tmp/azure-cli \
    RCLONE_CONFIG=/config/rclone.conf

ENTRYPOINT ["/bin/bash", "/app/sync-azure-to-drive.sh"]
CMD ["--dry-run"]
