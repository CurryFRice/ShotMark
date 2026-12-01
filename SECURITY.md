# Security

## Reporting

Please report security issues privately using GitHub's security advisory
feature for this repository. Do not open a public issue for a vulnerability
that could put users at risk.

## Local services

The optional Hy-MT3 translation runtime starts a loopback-only HTTP server.
ShotMark generates a random port and API key per server session and passes the
key in the `Authorization` header. The server is intended for the app only and
is terminated when the model is unloaded or the app quits.

## Permissions

- Screen Recording: required for screenshots.
- Accessibility: optional, only for automated scrolling; never used for
  keystroke logging or general input monitoring.

## Repository hygiene

The repository is configured not to include model weights, generated
third-party runtime binaries, local build output, user preference files,
environment files, logs, or credentials. Never commit a personal access token,
`.env` file, or model downloaded under Application Support.
