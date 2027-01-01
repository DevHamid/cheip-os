# Use OpenRC for the console baseline image, not systemd

We force `pmbootstrap config service_manager openrc` for the OnePlus 5T console baseline, because the console UI defaults to systemd and no usable aarch64 systemd binary package is available to pmbootstrap's repositories: `pmbootstrap install` then cross-compiles all of systemd under QEMU emulation (4317 objects, estimated hours), which hung two builds.

## Considered Options

- **Let install build systemd under QEMU**: Correct long-term if upstream ships binaries, but currently infeasible in CI time limits and unnecessary for a console baseline whose purpose is to verify boot and USB networking.
- **Skip the console baseline and build the Cheip UI directly**: Also triggered the systemd default through the UI selection at the time; OpenRC selection alone fixes the build without changing the planned bring-up order.

## Consequences

- The baseline image boots with OpenRC, matching the archived `oneplus-dumpling` port and our `rc-update`-based service scripts (`diag-router`, modem services). If a future stage needs systemd, the service manager choice has to be revisited explicitly.
