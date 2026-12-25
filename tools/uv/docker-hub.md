# Unofficial uv image

**Not made or endorsed by Astral, and with no support.** If you are not sure which image to take, take the
[official one](https://docs.astral.sh/uv/guides/integration/docker/).

A small image of [uv](https://github.com/astral-sh/uv), the Python package manager. Each night,
[scratchsmith](https://github.com/schubydoo/scratchsmith) packs the program that Astral publishes, together with only
the Debian libraries that it needs. There is no shell and no package manager of Debian in it, it runs as a non-root
user, and it is signed. It is for `linux/amd64` only.

## Run it

```sh
docker run --rm scratchsmith/uv run --python 3.13 --no-project python -c 'print("hello")'
```

The [README](https://github.com/schubydoo/scratchsmith-images#run-uv) says how to keep the downloads, and what does
not work without a shell.

## Tags

Only the newest version gets rebuilt. The same images are on GHCR as `ghcr.io/schubydoo/scratchsmith-images/uv`.

- `X.Y.Z-rN`, such as `0.14.0-r2`: one build. It never moves.
- `X.Y.Z`: this version of uv. It moves when Debian's libraries or the packing change.
- `0.14`: the newest `0.14` version. From uv 1.0 on, this tag is the major version, such as `1`.
- `latest`: the newest version that we publish.

## Verify it

With [cosign](https://docs.sigstore.dev/cosign/system_config/installation/) 3.1.6 or later:

```sh
cosign verify docker.io/scratchsmith/uv:latest \
  --certificate-identity https://github.com/schubydoo/scratchsmith-images/.github/workflows/nightly.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

The list of what is in the image (SBOM) is signed too. See
[how to check it](https://github.com/schubydoo/scratchsmith-images#verify-an-image).

## Source, problems and licences

- [The source and the nightly runs](https://github.com/schubydoo/scratchsmith-images)
- [Report a problem of this image](https://github.com/schubydoo/scratchsmith-images/issues). If the official uv has it
  too, report it [to uv](https://github.com/astral-sh/uv/issues).
- uv is under Apache-2.0 or MIT. The licences of uv and of the Debian packages are in the image. The name uv belongs to
  its owner.
