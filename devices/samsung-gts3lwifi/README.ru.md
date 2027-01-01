# Samsung Galaxy Tab S3 (`samsung-gts3lwifi` - SM-T820 / SM-T825)

Español | [English](README.en.md) | [Русский](README.ru.md) | [中文](README.zh.md)

Mne udalos zapustit Cheip OS 0.6.46 na svoem SM-T825. Zagruzka idet cherez lk2nd,
shell otkryvaetsya v 2048x1536. Zdes napisano, chto rabotalo pri proverke i chto
esche net. `device.json` soderzhit tot zhe spisok v mashinochitaemom vide
(`works` / `missing`, `tested: 0.6.46`).

Port pokryvaet obe tabletki:

- **SM-T820** (Wi-Fi, `gts3lwifi`, APQ8096, `qcom,msm-id = 291`)
- **SM-T825** (LTE, `gts3llte`, MSM8996, `qcom,msm-id = 246`)

U nikh odin kernel i odin rootfs. lk2nd vybiraet derevo ustroystva po
`qcom,msm-id` i `board-id`, poetomu dvukh obrazov ne ponadobilos.

## Chto provereno (SM-T825, 27 dek 2026)

- Ekran rabotaet. 2048x1536 Super AMOLED (`ams968hh01`) pri 60 Hz.
- GPU rabotaet. Adreno 530 s `freedreno`; shell rabotaet na `linuxkms-femtovg`
  i `skia-opengl`.
- Sensornyj vvod rabotaet. Synaptics s5807 (RMI4) otvechaet na realnye
  kasaniya, digitalizator W9019 tozhe registriiruetsya. S Pen poka nichego ne
  delaet.
- Wi-Fi i Bluetooth rabotayut. QCA6174 skaniruet, podklyuchaetsya k moej seti
  5 GHz, kontroler Bluetooth poyavlyaetsya pod BlueZ. Fajly firmware berutsya iz
  samoj tabletki (sm. Primechaniya).
- Vosproizvedenie zvuka rabotaet cherez ADSP.
- Batareya i zaryadka korrektno otobrajayutsya cherez izmeritel SM5705.
- Fona rik rabotaet.
- Waydroid rabotaet. F-Droid i Aurora zapuskayutsya, no pervyj start medlennyj,
  poka kontejner prosypaetsya.

Chto esche ne rabotaet: S Pen, kamera, mikrofon, datchiki, povorot, zhdushij
rezhim, opechatok, modem. Kamery - blizhajshij promah: IMX258 i S5K5E3 vidny
cherez libcamera, no otkrytie odnoj zavisae na shine CCI. V `pkg/` lezhat
nebolshie fajly nastrojki softisp, tak kak pipeline ih potrebuetsya, kogda
timeout ispravyat. Mikrofon perechislyaet marshruty ALSA, no ne zapisyvaet;
nuzhen sobstvennyj UCM-marshrut dlya etoj tabletki. Skaner opechatkov Egis ET510
trebuet stock-blobov i TrustZone, poetomu ya ego poka ostavil.

Dva nastroyki poluchilis pri proverke na samoj tablete. Avtomaticheskij masshtab
UI (5,69) delal vse ogromnym, a 1,5 byl slishkom malyj, poetomu `pkg/shell.env`
zadaet `SLINT_SCALE_FACTOR=2.5`. `gts3-cpu-governor` takzhe fiksiruet vse yadra
na governore `performance` s polom 1,2 GHz, potomu chto `cheip-helper` snova
stavil `schedutil` i UI tormozil posle kazhdogo perezapuska.

Fotografii moej tabletki v etoj papke: `01-home-cheip-os-galaxy-tab-s3.jpg`
(domashnij ekran, vidno Aurora Store), `02-about-cheip-os-0.6.46.jpg` (stranica
O tablete) i `03-lockscreen-cheip-os.jpg`.

## Ustanovka

lk2nd idet v razdel `boot`, a Cheip OS idet v `userdata`, chto zamenyaet
Android. Polnye shagi v [`install.json`](install.json); zdes korotkaya versiya.

Riski: proshivka steret dannye tabletki. Do nachala sdelajte rezervnuyu kopiyu
fotografij, dokumentov i razdela `efs` (tam IMEI). Chtoby vernutsya v Android,
proshyjte tochnyj stock-firmware vashej modeli i CSC cherez Odin.

1. Sdelat rezervnuyu kopiyu i proshit lk2nd v razdel boot cherez Odin.
2. Iz fastboot lk2nd: `fastboot flash boot boot.img` i
   `fastboot flash userdata samsung-gts3lwifi.img`.
3. `fastboot reboot`.

Vozvrat v Android: vojti v Download mode i proshit stock-firmware vashej tochnoj
modeli i CSC cherez Odin 3.14.4.

## Fajly v etoj papke

- [`device.json`](device.json) - status i spisok works/missing.
- [`install.json`](install.json) - shagi, kotorye pokazyvaet web-ustanovshhik.
- [`pkg/`](pkg) - paket `cheip-device-samsung-gts3lwifi`. Eti helpery OpenRC
  zamenyayut systemd-units `device-samsung-gts3lwifi`;
  [`pkg/gts3-openrc-compat.md`](pkg/gts3-openrc-compat.md) sootnosit kazhdyj.
- [`kernel/README.md`](kernel/README.md) - otkuda kernel i kak on zafiksirovan.
- [`build.sh`](build.sh) - sobiraet pakety ustroystva i kernel iz
  [wh1ter0z3/gts3lwifi-mainline](https://github.com/wh1ter0z3/gts3lwifi-mainline),
  zafiksirovano na commit `2f7425911323c3261133bed6aeacfe368ff5f83a` i
  provereno po sha512 tarballa. S argumentom `image` takzhe ustanavlivaet i
  eksportiruet proshivamyj obraz.
- [`PROGRESS.md`](PROGRESS.md) - zhurnal popytok, chto proizoshlo i chto ostalos.

## Primechaniya po portirovaniyu

Pri pervoj zagruzke `venus` mozhet upast s -2, poka `gts3-firmware` ne skopiruet
svoi fajly, i to zhe mozhet sluchitsya odin raz s fajlami SLPI/ADSP. Wi-Fi
takzhe zavisit ot togo, chto `board-2.bin` prihodit tem zhe putem. Esli Wi-Fi
ili zvuk otsutstvuyut srazu posle pervoj zagruzki, perezagruzites odin raz i
proverte snova, prezhde chem schitat, chto chto-to slomano.

## Primechaniya

V etoj papke net proprietarnogo firmware i stock-obrazov. Ne udalyajte i ne
formatirujte `efs`, `modem`, `apnhlos` i `system`: `gts3-firmware` chitaet
firmware Wi-Fi, GPU, Venus, ADSP i SLPI, a takzhe kalibrovochnye dannye
datchikov iz etikh razdelov pri pervoj zagruzke.
