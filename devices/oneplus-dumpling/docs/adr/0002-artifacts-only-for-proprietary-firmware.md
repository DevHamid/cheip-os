# Fetch vendor firmware in CI and keep images as short-lived Actions artifacts

Cloud builds will download OnePlus 5/5T **Vendor Blobs** from the original porter's public firmware repository (`firmware-mainline-oneplus5`) without committing any blobs to git, and built images will be uploaded only as short-lived GitHub Actions artifacts rather than public GitHub Releases.

## Considered Options

- **Publish images to GitHub Releases**: Convenient for one-click downloads, but redistributes proprietary vendor firmware permanently from a public fork.
- **Extract firmware on-device at first boot**: Avoids bundling blobs in images, but adds bring-up complexity before basic boot and USB networking are proven.

## Consequences

- No proprietary files enter git history or permanent public releases; artifacts expire automatically after the Actions retention window.
