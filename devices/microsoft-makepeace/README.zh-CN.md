# Microsoft Lumia 640 XL（Makepeace）

[English](README.md) · 维护者 [nildeveloper](https://github.com/nildeveloper) · 移植中

Lumia 640 XL 系列共用 Makepeace 设备树。实机记录来自 **RM-1096**（LTE 双卡版，MSM8926，1 GB，ARMv7），其他变体仍待验证。
公共设备树无法识别手机实装的传感器或区分 LTE 变体。仅在确认加速度计为 **0x18 的 BMA250E** 时使用本流程。
若型号不明或传感器不同，请保留原卡配置。

[网页安装器](../../site/app.js)可选择 640 XL 的设备树。[手动安装](#安装和回退)会更新两份设备树和
`extlinux/extlinux.conf`，沿用对应版本的公共内核、initramfs、模块和系统软件。

## 硬件适配

- 将 0x1e 的 Kionix 节点替换为实机识别的 0x18 BMA250E，方向矩阵反转 X、Y 轴，保留 Z 轴。
- WLAN 收发中断 145 和 146 改为高电平触发。首次初始化仍可能报告 HAL 状态码 38。
- 默认保留输入设备树的基带绑定。已确认使用 MSM8926 的 LTE 机型可加 `--msm8926`，
  校验 S5 供电引用后切换绑定并移除 `qcom,ext-bhs-reg`。两种方式均保留 `cheip.off=modem`。

[构建脚本](build.sh)检查机型、CPU 启动地址、传感器供电、无线中断和启动项。
脚本直接修改二进制设备树，按输入版本读取 L15 和 L6 的供电引用，允许后续版本重新编号。
[cheip-bootfix](../../system/cheip-bootfix) 会保存启动分区根目录的副本，
安装器则选用 `/xl/` 下的副本，因此两份文件必须保持一致。

## 实测范围

RM-1096 曾从 0.6.42 存储卡启动，显示、触控、GPU 渲染和 USB 网络可用。
后续开发版识别了 BMA250E，屏幕可以旋转。Wi-Fi 有时需要重试，蓝牙音频偶有杂音。
公共镜像按本流程制卡后仍需实机验证。
重点复测旋转、Wi-Fi、蓝牙、扬声器输出，以及锁屏和唤醒时的背光开关。

相机、手电筒、通话、短信、移动数据和卫星定位尚不可用。
NFC 读卡、深度休眠和系统更新后能否保留适配尚未验证。

## 安装和回退

仅适用于已有可用 SD 引导的手机。先备份数据，保留原卡，另备一张 microSD 卡。
无需改动手机内部引导。

1. 从[上游发布页](https://github.com/cheipstudio-cmyk/cheip-os/releases)下载 `dist-qcom-msm8226.img.xz`，
   使用**对应版本**的 SHA-256 核对压缩包。例如[上游 0.6.46 公共镜像](https://github.com/cheipstudio-cmyk/cheip-os/releases/download/v0.6.46/dist-qcom-msm8226.img.xz)
   的 SHA-256 为 `4aed57cb644eddbd6d0416d0a059980d2066b35a19717d9cdbc7380578ebc5f6`。
   用 Etcher 写入备用卡。**所选磁盘会被清空。**
2. 开机前在 Linux 挂载卡的第一分区 `pmOS_boot`，安装 `device-tree-compiler`。
   按[安装命令](README.md#install)修改 `boot` 为实际挂载目录，从仓库根目录执行。
   示例使用 RM-1096 的 `--msm8926` 参数。未确认是 MSM8926 的机型应省略该参数。
   脚本在电脑上生成文件，随后将两份设备树和启动配置依次写入卡并比对。出现错误立即停止。
3. 校验通过后安全弹出，关机插卡，退出安装器调试模式并启动。完成初始设置并修改密码。
   回退时关机换回原卡。

**后续版本**请从新卡自身的启动分区生成文件，切勿直接沿用旧版 DTB。
若检查失败，停止写入并记录版本、RM 型号及错误信息。脚本需在电脑上手动运行。
OTA 更新后请复核实际使用的设备树和启动参数。

## 验证

检查触控、USB 网络及四个 CPU 核心。查看 `/sys/bus/iio/devices/iio:device*/name`
是否出现 BMA 设备，再单独测试屏幕旋转。记录冷启动到 Wi-Fi 首次关联的耗时。
确认 `/proc/cmdline` 包含 `cheip.off=modem`，保持基带关闭。
通过 USB 保存[手机报告](http://172.16.42.1/log.txt)，对外分享前移除个人信息。
