# How a port becomes official

Anyone can fork Cheip OS and run it on any device. An **official** device is
one that this repository builds with every release, updates over the air
and offers in the installer. This page is how a device gets there.

## The steps

1. **Request.** An issue made with the *Device request* form. It gets a
   colour: 🟢 `port: possible`, 🟡 `port: needs work`, ⚪ `port: not supported`.
2. **Someone ports it.** They say so in the issue and it gets
   `port: in progress`. Porting happens in their fork.
3. **Pull request.** One folder, `devices/<codename>/`, with its
   `device.json` and the files the device needs ([PORTING.md](PORTING.md)).
   Changes to the shared system go in separate pull requests.
4. **Testing.** Once merged, the device has status `testing`: every release
   is built for it and offered on the test channel only.
5. **Ready.** When it boots, touch, Wi-Fi and updates work, the status
   becomes `ready`: the device is in the installer and on the stable channel.

## What goes in your folder

Everything for your device lives in `devices/<codename>/`, nothing outside it
(a check turns the pull request red otherwise):

| File | What it is |
|---|---|
| `device.json` | name, codename, chip, RAM, `status`, `maintainer` (your GitHub name), what works and what doesn't |
| `kernel/` | your kernel patches and `config-additions` |
| `build.sh` | builds what your device needs besides the shared system (bootloader, boot image). The release runs it with the system already built |
| `install.json` | the install steps the web installer shows, written by you since you know the device |
| `README.md` | status, known issues, and an **Install** section a person can follow by hand |

`install.json` example:

```json
{
  "method": "fastboot",
  "before": ["Unlock the bootloader", "Charge to at least 50%"],
  "flash": [
    { "partition": "boot", "file": "lk2nd-msm8909.img" }
  ],
  "after": ["Boot from the microSD card"]
}
```

## Asking for review

1. Open the pull request from your fork. Draft is fine while you work.
2. When it builds and boots, press **Ready for review**: the owner is asked
   to review automatically.
3. After the merge your device is `testing`: built with every release and
   offered on the test channel. You test those builds; the owner can't test
   every device.
4. When you're happy with it, set `"status": "ready"` in a small pull request.
   The owner approves it and the device shows up in the installer with your
   steps.

Fixes to a device that is already in, made by its maintainer and touching only
its folder, go in by themselves once the checks pass.

> The release matrix (one build and one update channel per device) and the
> installer reading `install.json` are being built now. Prepare your folder
> this way and it plugs in without changes.

## Rules

- **Every official device has a maintainer** who owns it and tests builds.
  A device without a maintainer for three releases goes back to `testing`.
- **One version for every device.** 0.6.35 is 0.6.35 everywhere.
- **Stable per device.** A release reaches a device's stable channel only
  when its maintainer has tested it (`"tested"` in `device.json`). A release
  with nothing new for a device does not have to be promoted for it.
- **The changelog** has an *All devices* part and one part per device that
  changed.
- **Only the project owner** merges pull requests, starts releases and
  promotes a release to stable.

## Not official, still welcome

Ports that stay in a fork (devices booted from RAM or over a cable, one-off
experiments) are welcome: post them in the issue of the device or in the
[Telegram group](https://t.me/cheipos).
