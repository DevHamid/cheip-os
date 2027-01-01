# Start from the community msm8998 6.1 kernel fork

We will base the OnePlus 5T port on `msm8998-mainline/linux` (`mainline/6.1`) and keep the archived postmarketOS `6.0` kernel only as a fallback reference, because `6.1` already includes the OnePlus 5T display panel, GPU, and Wi-Fi support and has a recent 2026 working report with a known `ath10k` Wi-Fi stability fix.

## Considered Options

- **Archived postmarketOS 6.0 kernel**: Known to build as of May 2026, but older and suffers severe Wi-Fi drops under load; kept only as a comparison/fallback.
- **Latest upstream mainline kernel**: Receives ongoing security fixes, but lacks the Samsung S6E3FC1 panel driver and enabled GPU/Wi-Fi nodes for `oneplus-dumpling`, making initial bring-up much harder.

## Consequences

- The `6.1` fork has been largely unmaintained since 2023 and lacks later security patches, so the device is treated strictly as an experimental machine and not for sensitive data.
