# Nextcloud MCP server image with the Dex scope-agnostic patch (§2.1 of the
# integration plan).
#
# The upstream image (ghcr.io/cbcoutinho/nextcloud-mcp-server) is taken as-is
# and the patch is applied by overlaying exactly two pure-Python modules in the
# already-built virtualenv, so the upstream build is not re-executed:
#
#   - nextcloud_mcp_server/config.py          (adds OIDC_SKIP_SCOPE_CHECKS)
#   - nextcloud_mcp_server/auth/scope_authorization.py (scope-agnostic mode)
#
# Both files under patches/ are the upstream sources at the pinned commit with
# the patch applied; patches/oidc-skip-scope-checks.patch is the same change as
# a unified diff for review (applies cleanly to the pinned commit).
#
# When upgrading, pin the image tag AND the upstream commit the patched files
# were taken from together. Currently:
#   image tag : v0.251.0
#   commit    : 62c8337e3dd81320811d8dad302dc163c8ab68ae
#
# Build and publish before deployment (the platform pulls images by name):
#   docker build -t safebox/nextcloud-mcp-server:latest .
#   docker push   safebox/nextcloud-mcp-server:latest
#
# The entrypoint matches the upstream image; the platform appends
#   --transport streamable-http --oauth --port 8000
# as the container command.
ARG NCMCP_VERSION=v0.251.0
FROM ghcr.io/cbcoutinho/nextcloud-mcp-server:${NCMCP_VERSION}

COPY patches/nextcloud_mcp_server/config.py /opt/venv/lib/python3.14/site-packages/nextcloud_mcp_server/config.py
COPY patches/nextcloud_mcp_server/auth/scope_authorization.py /opt/venv/lib/python3.14/site-packages/nextcloud_mcp_server/auth/scope_authorization.py

ENTRYPOINT ["/opt/venv/bin/nextcloud-mcp-server", "run", "--host", "0.0.0.0"]
