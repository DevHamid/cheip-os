# Samsung Galaxy Tab S3 (`samsung-gts3lwifi` - SM-T820 / SM-T825)

Español | [English](README.en.md) | [Русский](README.ru.md) | [中文](README.zh.md)

Wo zai zi ji de SM-T825 shang pao tong le Cheip OS 0.6.46. Tong guo lk2nd qi
dong, shell zai 2048x1536 xianshi. Ben ye shuo ming ce shi shi na xie gong
neng zheng chang, na xie hai mei you. `device.json` li you tong yang de lie
biao, yi ji qi qi du xing shi (`works` / `missing`, `tested: 0.6.46`).

Ben port fu gai liang kuan ping ban:

- **SM-T820** (Wi-Fi, `gts3lwifi`, APQ8096, `qcom,msm-id = 291`)
- **SM-T825** (LTE, `gts3llte`, MSM8996, `qcom,msm-id = 246`)

Ta men gong yong yi ge kernel he yi ge rootfs. lk2nd gen ju `qcom,msm-id` he
`board-id` xuan ze she bei shu, suo yi bu xu yao liang ge jing xiang.

## Ce shi guo de (SM-T825, 2026 nian 12 yue 27 ri)

- xian shi zheng chang. 2048x1536 Super AMOLED (`ams968hh01`), 60 Hz.
- GPU zheng chang. Adreno 530, shi yong `freedreno`; shell zai `linuxkms-femtovg`
  he `skia-opengl` xia yun xing.
- chu mo zheng chang. Synaptics s5807 (RMI4) dui zhen shi dian ji you xiang ying,
  W9019 shu zi hua qi ye hui zhu ce. S Pen hai mei you ren he fan ying.
- Wi-Fi he Bluetooth zheng chang. QCA6174 ke yi sao miao, jia ru wo de 5 GHz
  wang luo, Bluetooth kong zhi qi zai BlueZ xia chu xian. Firmware wen jian lai
  zi ping ban zi shen (jian Notas).
- yin pin bo fang tong guo ADSP zheng chang.
- dian chi he chong dian tong guo SM5705 dian liang ji bao gao zheng chang.
- shou dian tong zheng chang.
- Waydroid zheng chang. F-Droid he Aurora ke yi qi dong, dan shou ci qi dong jiao
  man, yin wei rong qi xing lai xu yao shi jian.

Hai mei you zheng chang de: S Pen, xiang ji, mai ke feng, chuan gan qi, xuan zhuan,
xuan fu, zhi wen, dian xin. Xiang ji shi zui jie jin de shi bai: IMX258 he
S5K5E3 ke yi tong guo libcamera kan dao, dan da kai yi ge shi hui zai CCI zong
xian shang chao shi. `pkg/` li fang le xiao xing softisp diao zheng wen jian,
yin wei zhe tiao liu cheng xiu hao chao shi hou hui yong dao. Mai ke feng neng
lie chu ALSA lu you, dan bu neng lu yin; xuyao zhe kuai ping ban zi ji de UCM
lu you. Egis ET510 zhi wen du qi xuyao stock blob he TrustZone, suo yi wo xian
fang zai yi bian.

Liang ge diao zheng lai zi zai ping ban shang de ce shi. UI zi dong suo fang
(5.69) rang yi qie bian de tai da, 1.5 you tai xiao, suo yi `pkg/shell.env` she
zhi `SLINT_SCALE_FACTOR=2.5`. `gts3-cpu-governor` ye ba suo you he xin suo ding
dao `performance` governor, di xian 1.2 GHz, yin wei `cheip-helper` hui ba ta
zhong zhi wei `schedutil`, mei ci chong qi hou UI jiu bian man.

Wo de ping ban zhao pian zai ben wen jian jia li: `01-home-cheip-os-galaxy-tab-s3.jpg`
(zhu ping mu, ke jian Aurora Store), `02-about-cheip-os-0.6.46.jpg` (guan yu ping
ban ye mian) he `03-lockscreen-cheip-os.jpg`.

## An zhuang

lk2nd jin ru `boot` fen qu, Cheip OS jin ru `userdata`, hui ti huan Android.
Wan zheng bu zhou zai [`install.json`](install.json); zhe li shi jian ban.

Feng xian: shua ji hui qing chu ping ban shu ju. Kai shi qian qing xian bei fen
zhao pian, wen jian he `efs` fen qu (li mian you IMEI). Yao hui dao Android,
yong Odin shua ru ni de xing hao he CSC de zhun que stock firmware.

1. Bei fen ping ban, ran hou yong Odin ba lk2nd shua jin boot fen qu.
2. cong lk2nd fastboot: `fastboot flash boot boot.img` he
   `fastboot flash userdata samsung-gts3lwifi.img`.
3. `fastboot reboot`.

Hui dao Android: jin ru Download mode, yong Odin 3.14.4 shua ru ni de xing hao he
CSC de zhun que stock firmware.

## Ben wen jian jia li de wen jian

- [`device.json`](device.json) - zhuang tai he works/missing lie biao.
- [`install.json`](install.json) - wang ye an zhuang qi xian shi de bu zhou.
- [`pkg/`](pkg) - `cheip-device-samsung-gts3lwifi` bao. Zhe xie OpenRC helper
  ti huan `device-samsung-gts3lwifi` de systemd dan yuan;
  [`pkg/gts3-openrc-compat.md`](pkg/gts3-openrc-compat.md) dui ying mei yi ge.
- [`kernel/README.md`](kernel/README.md) - kernel lai yuan he gu ding fang shi.
- [`build.sh`](build.sh) - cong
  [wh1ter0z3/gts3lwifi-mainline](https://github.com/wh1ter0z3/gts3lwifi-mainline)
  bian yi she bei he kernel bao, gu ding dao commit
  `2f7425911323c3261133bed6aeacfe368ff5f83a`, bing yong tarball de sha512 yan
  zheng. Dai `image` can shu shi, ye hui an zhuang bing dao chu ke shua jing
  xiang.
- [`PROGRESS.md`](PROGRESS.md) - chang shi ji lu, fa sheng le shen me, hai sheng
  xia shen me.

## Port guo cheng bei zhu

Di yi ci qi dong shi, `venus` ke neng bao -2, zhi dao `gts3-firmware` ba wen jian
fu zhi hao; SLPI/ADSP wen jian ye ke neng zhi fa sheng yi ci. Wi-Fi ye yi lai
`board-2.bin` tong yang de fang shi dao da. Ru guo di yi ci qi dong hou jiu que
shao Wi-Fi huo yin pin, xian chong qi yi ci, zai que ren shi fou zhen de you
wen ti.

## Bei zhu

Ben wen jian jia li mei you si you firmware huo stock jing xiang. Bu yao shan
chu huo ge shi hua `efs`, `modem`, `apnhlos` huo `system`: `gts3-firmware` hui
zai di yi ci qi dong shi cong zhe xie fen qu du qu Wi-Fi, GPU, Venus, ADSP,
SLPI de firmware he chuan gan qi jiao zhun shu ju.
