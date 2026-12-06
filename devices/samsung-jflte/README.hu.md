# Samsung Galaxy S4 (`samsung-jflte`)

[English](README.md)

A GT-I9505 típusról van szó, vagyis az S4 Snapdragonos változatáról:
APQ8064 (Snapdragon 600, négy Krait mag, legfeljebb 1,89 GHz), 2 GB RAM,
Adreno 320, 1080×1920-as Super AMOLED kijelző, BCM4335 Wi-Fi. Az Exynos
processzoros S4 (GT-I9500) másik telefon, arra ez a port nem jó.

## Telepítés

A Cheip OS a telefon belső tárhelyéről (userdata) fut, az Android lekerül
a telefonról. Előtte ments le mindent, és másold át a gépre az `efs`, a
`modemst1` és a `modemst2` partíciót is, mert ezekben van az IMEI. A
részletes lépések az [`install.json`](install.json) fájlban vannak
(angolul és olaszul). Röviden:

1. Kell egy feloldott bootloader és a TWRP. Ha a telefonodon egyedi ROM
   (például crDroid vagy LineageOS) van, ez a kettő már megvan.
2. A TWRP-ben írd fel az `lk2nd.img` fájlt (`lk2nd-msm8960`) a `boot`
   partícióra.
3. A TWRP-ben írd fel a Cheip OS rendszerképét (`samsung-jflte.img`) a
   `userdata` partícióra, például így:
   `cat samsung-jflte.img | adb shell -T "dd of=/dev/block/platform/msm_sdcc.1/by-name/userdata bs=4M"`
4. Indítsd újra a telefont. Az lk2nd magától elindítja a rendszert.
   `fastboot flash boot` nem kell: a kernel 22 MB-os, és amúgy sem férne
   el a 10 MB-os boot partíción.

Vissza Androidra: indítsd el a TWRP-t (Hangerő fel + Home +
bekapcsológomb), és állítsd vissza a mentést, vagy telepíts egy Android
ROM-ot.

## Mi működik

Működik: kijelző, érintés, grafikus gyorsítás (GPU), Wi-Fi, hang
(hangszóró), töltés és akkumulátor, USB-hálózat, bekapcsoló-, hangerő- és
Home gomb, a processzor órajelének szabályozása.

Még nem működik: automatikus forgatás, kamera és zseblámpa, Bluetooth
(nincs kipróbálva), mobilhálózat, mély alvás.

## Mit javít ez a mappa

- **Wi-Fi:** az S4 2013-as Wi-Fi-firmware-e nem tudja végigvinni a
  jelszavas kézfogást azokkal a WPA2-es routerekkel, amelyek még a régi
  TKIP-titkosítást is felkínálják (sok szolgáltatói router ilyen). Ilyenkor
  a rendszer hibás jelszót jelez, pedig a jelszó jó. A javítás a
  kézfogást a firmware helyett a rendszerre bízza.
- **Kijelző:** a Cheip OS a Lumia kijelzővezérlőjének címére írná a képet.
  Az S4-en ott más hardver van, ezért a képernyő elsötétült. Itt a
  szabványos Linux-kijelzőkezelés (KMS) fut, GPU-gyorsítással, 60 Hz-en.
- **Háttérvilágítás:** indulás után magától nem kapcsolt be, ezt egy kis
  indítószkript pótolja, amíg nincs rá rendes javítás.
- **Kernel:** az [apq8064-mainline](https://github.com/apq8064-mainline/linux)
  `s4_staging` ága. Ebben benne van a processzor órajelének szabályozása,
  a hang és a töltésvezérlő. A postmarketOS-es alapkernellel is elindul a
  telefon, de azzal a processzor 384–918 MHz-en ragad, és nincs hang.
