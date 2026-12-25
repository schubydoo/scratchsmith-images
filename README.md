# Unofficial images, packed with scratchsmith

Small container images of popular tools. Each night, [scratchsmith](https://github.com/schubydoo/scratchsmith)
packs the program that upstream publishes, together with only the Debian libraries that it needs. There
is no shell and no package manager in them, they run as a non-root user, and they are signed.

| Tool | Image on GHCR | The same image on Docker Hub | The official one |
|---|---|---|---|
| [uv](https://github.com/astral-sh/uv), made by Astral | `ghcr.io/schubydoo/scratchsmith-images/uv` | [`docker.io/scratchsmith/uv`](https://hub.docker.com/r/scratchsmith/uv) | [Using uv in Docker](https://docs.astral.sh/uv/guides/integration/docker/) |

**These images are not made or endorsed by the projects whose programs they hold, and they come with no
support.** If you are not sure which image to take, take the official one.

## Run uv

```sh
docker run --rm ghcr.io/schubydoo/scratchsmith-images/uv \
  run --python 3.13 --no-project python -c 'print("hello")'
```

uv downloads Python and starts it. The image is for `linux/amd64` only. On 2026-12-25, uv 0.14.0 was
18.9 MB to download. The official image was 19.9 MB for `0.14.0`, which has no libraries for a downloaded Python, and
49.8 MB for `0.14.0-trixie-slim`.

- **The download is gone when the container ends.** To keep it, add `-v uv-tmp:/tmp`.
- **With `--read-only`, uv must be able to start programs in `/tmp`.** Add `--tmpfs /tmp:mode=1777,exec`.
- **There is no shell.** So `docker exec … sh` does not work, and a package that needs a shell or a
  compiler to install does not either.

## Which registry

Docker Hub gets the image that GHCR has, with the same digest and tags and its own signature. Take the registry that
you like, and use its name in the commands on this page.

- **GHCR** gets each image first. After a failed night, the tags of the two can differ until a later run repairs them,
  and Docker Hub can miss a tag such as `0.14.0-r2` for good.
- **Docker Hub** limits how much you can pull, above all with no login. There, the registry itself refuses to move a
  tag such as `0.14.0-r2`. On GHCR, only our workflow keeps that promise.

## Tags

| Tag | What it promises |
|---|---|
| `0.14.0-r2` | One build: the version, then the number of the nightly run that put it on GHCR. We never move it. |
| `0.14.0` | This version of uv. It moves when Debian's libraries or the packing change. |
| `0.14` | The newest `0.14` version. For a tool from version 1.0 on, this tag is the major version, such as `3`. |
| `latest` | The newest version that we publish. |

Only the newest version gets rebuilt. When the next version of uv is here, `0.14.0` stays as it is and gets no
more fixes from Debian. A new version of uv can take a week or more to arrive.

To be sure that you always get the same image, use its digest: `…/uv@sha256:…`.

## Verify an image

You need [cosign](https://docs.sigstore.dev/cosign/system_config/installation/) 3.1.6 or later. This
checks that the nightly workflow of this repository signed the image:

```sh
cosign verify ghcr.io/schubydoo/scratchsmith-images/uv:latest \
  --certificate-identity https://github.com/schubydoo/scratchsmith-images/.github/workflows/nightly.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

The list of what is in the image (SBOM, in CycloneDX format) is signed too. This checks it and saves it
to `sbom.json`:

```sh
cosign verify-attestation ghcr.io/schubydoo/scratchsmith-images/uv:latest --type cyclonedx \
  --certificate-identity https://github.com/schubydoo/scratchsmith-images/.github/workflows/nightly.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com |
  jq '.payload | @base64d | fromjson | .predicate' > sbom.json
```

A good signature shows where the image comes from. It does not show that the program is free of bugs.

## How the nightly run works

1. **Pack.** It takes the current Debian 13 with all its updates, checks the hash and the attestation of the
   upstream file, and packs the program.
2. **Test.** The image does real work with a read-only root filesystem and no capabilities. For uv: change a project's
   version with no network, then download Python and a package, and fetch a page over HTTPS.
3. **Publish.** If the image changed, it is pushed to GHCR without a version tag, signed and verified. The tags move only
   after that. Then Docker Hub gets the same image in the same way, and the run fails if the digest is not the same.
4. **Check.** It pulls the tags from both registries as a user does, with no login, then verifies and tests the image.

If a run fails, it opens an [issue](https://github.com/schubydoo/scratchsmith-images/issues?q=label%3Anightly-failure),
and the next good run closes it.

## Report a problem

- **The official program has the same problem:** report it to its own project, for uv
  [here](https://github.com/astral-sh/uv/issues).
- **Only our image has it:** open an [issue](https://github.com/schubydoo/scratchsmith-images/issues) with the
  digest of the image and the command that you ran.
- **A security problem in our images or in scratchsmith:** use the
  [private form of scratchsmith](https://github.com/schubydoo/scratchsmith/security/advisories/new).

## Licences

The files of this repository are under the [MIT licence](LICENSE). The programs keep their own licences: uv is under
Apache-2.0 or MIT. Each image holds the licence of its program in `/usr/share/licenses/`, and the copyright files of its
Debian packages in `/usr/share/doc/`. The SBOM names the exact version of each package, and
[snapshot.debian.org](https://snapshot.debian.org/) has its source code. The names of the programs belong to their owners.
