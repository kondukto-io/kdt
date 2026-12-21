ARG BASE_IMAGE=cgr.dev/chainguard/static:latest@sha256:9616212efb30553fb3426d2ce6dc82ff0c0199b209052683a76401331b654b80
FROM ${BASE_IMAGE}

LABEL maintainer="Invicti ASPM <support@invicti.com>"

# Run as the unprivileged chainguard user.
USER 65532

WORKDIR /app

# Copy the non-FIPS linux/amd64 binary to WORKDIR.
COPY --chown=65532:65532 --chmod=755 _release/kdt-linux-amd64 /app/kdt

# Command to run the executable
ENTRYPOINT ["./kdt"]
