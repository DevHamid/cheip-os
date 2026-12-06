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
