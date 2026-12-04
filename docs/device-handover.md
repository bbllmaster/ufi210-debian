# 随身 WiFi 设备调试交接文档

> 整理时间：2026-12-04
> 修订：2026-12-05（第五章重写；新增 UFI-1_WAM_V1.13 章节；历史排查 4.5/4.6/4.7 移入附录并标注适用机型）
> 涉及设备：openstick（设备 A）/ jz04 / zu02 / UFI-1_WAM_V1.13 / UFI001B / UFI001C

本文件只记录**结论与可复现的验证方法**。镜像构建、内核 deb、modem 服务开关等操作都已固化进仓库脚本，
不要再按文档手敲（对照表见附录 B）。

---

## 一、设备与登录信息

| 项目 | 设备 A（openstick） | jz04 | zu02 | UFI-1_WAM_V1.13 |
|---|---|---|---|---|
| 板级 model | — | `JZ04 (jz04_v21)` | `DW01 (ZU02_main_v1.1)` | `UFI-1_WAM_V1.13` |
| target | — | `jz04_v21` | `zu02-dw01` | `ufi-1-wam-v1.13` |
| 平台 | MSM8936 / aarch64 | MSM8909 / armv7l | MSM8909 / armv7l | MSM8909 / armv7l |
| eMMC 扇区数 | — | 7,569,408 | 7,634,944 | 7,471,104（4 GB） |
| 系统 | Debian 11 bullseye | Debian 13 trixie | Debian 13 trixie | Debian 13 trixie |
| 内核 | 5.15.0-handsomekernel+ | 7.0.0-msm8909 | 7.0.0-msm8909 | 7.0.0-msm8909（server） |
| MPSS 固件 | 2016 | 2017 | 2015 | 2015 |
| 蜂窝 | 无信号（射频/固件） | 可用（MM 1.20.4） | 可用（MM 1.24） | 不可用（已屏蔽） |
| 主机名 | openstick | ufi210 | ufi210 | ufi210 |
| 登录 | root + 公钥 | root + 公钥 | root + 公钥 | root + 公钥 |

> **识别设备靠 IMEI，不靠 model 和主机名**。三台 ufi210 外形、hostname、USB 口（`192.168.68.1`）完全一样，
> 且 `jz04` 长期跑 zu02 的 DTB 时 `/proc/device-tree/model` 会显示 `DW01 (ZU02_main_v1.1)`。
> 更可靠的是 eMMC 扇区数（见上表）或 `androidboot.serialno`。

> **IMEI 不写入公开仓库**：按 `docs/licensing.md`，IMEI / EFS / NV 属禁止入库的标识信息。
> 现场核对请查机身标签或本地登记表；本文件只出现机型与 eMMC/serialno 这类非唯一标识。

> **IP 说明**：`192.168.68.1` 是设备自己的 USB 管理口（开 AP 时作 LAN 口）；`192.168.137.x` 是设备连电脑热点
> `abs` 时拿到的 WiFi 地址。⚠️ `192.168.68.1` 同时也是 UFI001C 的 `usb0` 地址，两台不要同时插在电脑上。

**登录注意事项**：

- 本机 `~/.ssh/known_hosts` 有格式损坏行（invalid line），`ssh-keygen -R` 处理不了。
- 连接新设备时带参数绕过：
  `ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null root@192.168.68.1`

---

## 二、已完成工作

### 1. 软件源修复 + iperf3 安装（设备 A / 192.168.137.174）

**原问题**：网易源连不上、Mobian 源 404，apt 全面报错。

**处理**：
- 备份原文件为 `/etc/apt/sources.list.bak.20261204`、`mobian.list.bak.20261204`；禁用 Mobian 源（用户确认可不管）。
- 最终源配置：
  ```
  deb https://mirrors.tuna.tsinghua.edu.cn/debian/ bullseye main contrib non-free
  deb https://mirrors.tuna.tsinghua.edu.cn/debian/ bullseye-updates main contrib non-free
  deb [trusted=yes] https://archive.debian.org/debian-security bullseye-security main contrib non-free
  ```
- 关键坑：Debian 11 已归档，清华/官方 security 源的索引里仍有 `iperf3 3.9-1+deb11u3`，但 .deb 已 404，只有 archive.debian.org 有，故安全源必须指向归档站。
- 依赖坑：`libiperf0` 原为半安装状态，缺 `libsctp1`，先 `apt-get -f install` 补齐。

**结果**：`iperf3 3.9-1+deb11u3` 安装成功，回环测速约 3.63 Gbits/sec。

---


### 2. 镜像与内核改为仓库构建（不再手工）

- rootfs / boot / QCDT 全部由 `build.sh` 按 `targets/<target>.conf` 生成，见 `docs/release-build.md`。
- 内核走 deb 包升级（`ufi210-kernel-image` / `ufi210-kernel-image-server`），见 `docs/kernel-deb.md`。
- modem 服务开关是仓库脚本 `ufi210-modem off|on|status`，不需要现场 `systemctl disable` 一串服务。
- 健康检查是仓库脚本 `ufi210-doctor`（只读，PASS/WARN/FAIL，退出码 0/1）。

---

## 三、蜂窝状态（按机型，2026-12-05）

结论先行：**jz04 与 zu02 的蜂窝都已可用且冷启动全自动**；UFI-1_WAM_V1.13 的 modem 在硬件/固件层面不可用，已主动屏蔽。
遇到蜂窝故障先跑 `ufi210-doctor`，不要凭历史结论猜。

### 3.1 jz04 —— 可用（MM 1.20.4，已固化进 rootfs）

- 根因：**MM 1.24 的 QMI 探测请求集**与这版 2017 MPSS 不兼容，触发 `Excep :0` 反复复位；不是内核 QRTR 缺陷，也不是卡/天线问题。
- 方案：MM 1.20.4 解包到 `/opt/mm120`，用排序最靠后的 drop-in `zzz-ufi210-mm120.conf` 压住 SimAdmin 写的 `zz-simadmin-debug.conf`。
- 状态：`mmcli` 显示 connected / CMCC / 71~75%，`wwan0` 每次重拨自动拿 IP，`Excep` 计数 0，断电重启零人工干预。
- 逐步排查过程与三处被推翻的误判见 **附录 A.1（4.6）**。
- 验证：`sudo ufi210-doctor` → `MODEM MANAGER BINARY` 必须 PASS 且显示 `/opt/mm120`。

### 3.2 zu02 —— 可用（系统 MM 1.24）

- 2015 固件对 MM 1.24 的探测更宽容，不需要侧载；`zu02-4g`（APN `cmnet`）由 **SimAdmin 接管拨号**，`autoconnect=no`，不要再加 NM autoconnect 或兜底服务。
- 注意：这台热重启 MM 会卡在 `creating modem with 5 ports`，必须整机重启；`simadmin-modem-recovery.timer` 触发该分支会留下 4G 不通的状态。
- 完整排查记录见 **附录 A.3（4.7）**。

### 3.3 UFI-1_WAM_V1.13 —— 不可用（已屏蔽）

- 原厂 Android 下也无法注册（signal 0、detached），判定为硬件/固件问题，不是软件配置。
- 已改刷 server 内核，并用 `ufi210-modem off` 屏蔽整条 modem 服务链。
- 该机上 `ufi210-doctor` 报 modem FAIL / `/dev/wwan0qmi0` 不存在属**预期结果**，不是故障。
- 细节见 **第六章**。

---

## 四、WiFi 吞吐实测（按机型与拓扑，2026-12-04 记录）

> 本章是当时的原始实测数据，保留用于判断「这是不是已知限制」。
> 结论：wcn36xx 是 1×1 单流、72 Mbps 天花板，瓶颈在设备发射方向，换天线无效。

> 注：原 192.168.137.174 已离线，现测速源为设备 B 的 WiFi 口 192.168.137.5。
> 192.168.137.1 是 Windows 上位机（移动热点虚拟网卡 `Microsoft Wi-Fi Direct Virtual Adapter #2`，链路 287 Mbps）。

**实测结果**：

| 测试 | 结果 |
|---|---|
| 本机 loopback 自测 | 5.33 Gbits/sec（证明本机协议栈正常） |
| 设备上行 `iperf3 -c 192.168.137.1` | **5.87 Mbits/sec**（重传 15） |
| 反向 `-R`（下载） | 7.07 Mbits/sec sender / 6.03 receiver |
| UDP 目标 20M | 实际 4.08 Mbits/sec，丢包 19% |
| ping 延迟 | 129~310 ms 大幅波动 |

**链路状态（关键）**：
- 连接热点 `abs`，2.4GHz 信道 1（2412 MHz），20 MHz 带宽。
- 协商速率：**RX 21.7 Mbit/s（MCS 2 short GI），TX 仅 6~12 Mbit/s 且波动**。
- 信号强度从 -28 dBm 漂到 -3~-4 dBm：`preamble: long`，说明过载/链路质量差。
- `tx retries: 0`，排除丢包重传主导；瓶颈在物理层速率协商。

**结论**：**瓶颈在 WiFi 链路本身，不在 iperf3/协议栈**。设备发射速率被协商到极低（6~12 Mbps），且信号过近饱和（-3 dBm）导致速率波动，实际吞吐只有 5~6 Mbps。

**建议**：
1. 拉开设备与热点的距离到 1~2 米（当前过近导致信号饱和）；
2. 换 5GHz 频段或更空闲的信道，避开 2.4G 信道 1 拥堵；
3. 检查 Windows 移动热点设置，确认未限速；
4. 若设备天线可调整，检查/增强天线；
5. 复测时观察 `iw dev wlan0 link` 的 tx bitrate 是否提升（目标上限约 MCS 7）。

### 补充实测：设备开 AP、电脑连 AP（2026-12-04 追加）

为排除"Windows 移动热点"这一侧的影响，做了反向拓扑测试：

- 设备侧：NM 的 hotspot 模式启动超时（wcn36xx 驱动配合问题），改用 `hostapd` 直接起 AP 成功。
  - SSID `SimAdmin`，密码不记录（现场询问），信道 6，WPA2-PSK/AES
  - wlan0 IP `192.168.69.1/24`，dnsmasq DHCP 分配 `192.168.69.10~50`
  - 注意：`nmcli device set wlan0 managed no` 后由 hostapd 接管；此配置为临时（配置文件在 `/tmp/hostapd-ufi.conf`、`/etc/dnsmasq.d/ufi210-ap.conf`），重启不保留
- 电脑侧：AX200 从"开热点"改为客户端连接 `SimAdmin`，拿到 `192.168.69.36`，ping 设备 1ms、0 丢包。

**测速结果**：

| 测试 | STA 模式（设备连电脑热点） | AP 模式（电脑连设备热点） |
|---|---|---|
| 上行 | 5.87 Mbits/sec | **14.0 Mbits/sec** |
| 反向 | 7.07 / 6.03 Mbits/sec | 10.5 / 10.4 Mbits/sec |

**链路状态**：电脑接收 54 Mbps、传输 18 Mbps；设备 AP 侧看客户端 tx 18.0 / rx 54.0 Mbit/s，信号 -4~-5 dBm（仍过近饱和）、tx retries 0。

**结论**：换成设备开 AP 后吞吐提升约 2.4 倍（5.9 → 14 Mbps），说明之前的慢速有相当一部分来自 Windows 移动热点侧；但绝对速率仍受限于 2.4GHz/20MHz 协商和低发射速率，且信号过近饱和依旧存在。要达到更高速度，仍需拉开距离、换 5GHz 或改善天线。

### 补充实测：设备 A / Debian 11 重新上线（2026-12-04 追加）

设备 A（`192.168.137.174`）重新接入后，通过 WiFi 连电脑热点 `192.168.137.1`，iperf3 3.9 仍在。

| 测试 | 结果 |
|---|---|
| 正向 `iperf3 -c 192.168.137.1 -t 10` | **28.0 Mbits/sec** sender / 27.1 receiver（重传 3） |
| 反向 `-R -t 8` | 29.5 Mbits/sec sender / 29.0 receiver |
| UDP 目标 30M | 实发 30.0 Mbits/sec，丢包 0.089%（23/25895），抖动 0.4ms |

**结论**：设备 A 的吞吐（约 28~30 Mbps，UDP 几乎零丢包）**明显快于设备 B（ufi210）的 5.9~14 Mbps**。两者连的是同一个 Windows 热点、同样贴得很近，说明瓶颈不在热点侧，而在设备 B 自身的 wcn36xx 无线栈/协商速率上。设备 A 的 `iwconfig` 显示 "no wireless extensions"（新驱动，工具不匹配），且 ICMP ping 100% 丢包（被限速/防火墙丢弃），但 TCP/UDP 流量完全正常——**测速不要以 ping 丢包为准**。

### 补充实测：设备 C / zu02（2026-12-04 追加）

又换了一台 zu02，仍占 `192.168.68.1`（USB 口），hostname 也是 `ufi210`，但**固件更新**：Debian 13 / 内核 `7.0.0-msm8909` / armv7l / iperf3 3.18（旧设备 B 是内核 5.x、iperf3 3.13）。免密重新部署了公钥。

拓扑同设备 B：设备开 AP（`SimAdmin`/密码不记录/信道6/`192.168.69.1`）、电脑连 AP。NM 的 AP 模式依旧超时（`802.1X supplicant took too long`），仍用 hostapd 起。**关键优化**：默认 hostapd 配置无 `ieee80211n`，客户端只协商到 802.11g（1 Mbps 链路）；加上 `ieee80211n=1` + `ht_capab=[HT40+][SHORT-GI-20][SHORT-GI-40]` 后重连，协商到 **802.11n、72.2 Mbps（MCS7 short GI）**。

| 测试 | 802.11g（默认） | 802.11n（优化后） |
|---|---|---|
| 正向（电脑→设备） | 14.0 Mbits/sec | **33.9 Mbits/sec** |
| 反向（设备→电脑 `-R`） | — | 17.5 / 17.2 Mbits/sec（重传 11） |

**链路状态**（AP 侧）：设备 tx 39.0 Mbps MCS4 / rx 72.2 Mbps MCS7，信号 -10 dBm（过近饱和）、tx retries 0（但反向 iperf 有 11 个重传）。

**结论**：开启 802.11n 后正向吞吐翻倍（14 → 33.9 Mbps），但仍低于设备 A（28~30 Mbps，且那还是连 Windows 热点）。反向明显偏慢且伴重传，说明 zu02 的**发射方向（MCS4）仍是瓶颈**，与信号过近饱和 + wcn36xx 驱动有关。建议拉开距离复测，并确认 hostapd 固化时带上 `ieee80211n=1`。

### 补充实测：zu02 连接电脑热点（STA 模式，2026-12-04 追加）

补测了 zu02 作为客户端连 Windows 热点 `abs`（192.168.137.1）的速度，完成四设备/拓扑对比。

- 切换： zu02 停 hostapd、删 AP 的 dnsmasq 配置，wlan0 交还 NM；电脑 WLAN 断开 SimAdmin、释放给热点。
- 热点 `abs` 密码不记录（现场询问；注意与电脑上另一个同名存档不同，填错会导致 4-way handshake 失败）。
- zu02 连上后拿到 `192.168.137.48`，信号 −25 dBm，rx 65.0 Mbps MCS6 / tx 39.0 Mbps MCS4。

| 测试 | zu02 连电脑热点（STA） | zu02 开 AP（对比） |
|---|---|---|
| 正向（→电脑） | **22.1 Mbits/sec**（重传 2） | 33.9 Mbits/sec |
| 反向（电脑→） | **38.8 / 37.7 Mbits/sec** | 17.5 Mbits/sec |
| UDP 目标 30M | 实发 23.6M，接收 21.5M，丢包 7.8% | — |

**结论**：zu02 连电脑热点时方向反转——正向 22 Mbps（比 AP 模式慢）、反向 39 Mbps（比 AP 模式快一倍）。说明**瓶颈始终在 zu02 的发射方向（tx 固定 MCS4 ≈ 39 Mbps）**：谁接收谁就慢。设备 A（Debian 11）连同一热点双向都 28~30 Mbps 且 UDP 零丢包，证明 Windows 热点侧与信号都不是问题，差距来自 zu02 的 wcn36xx 驱动/MCS4 上限。这也再次印证换天线无效。

#### 关于"换天线能否解决"的分析（2026-12-04）

**结论：换天线基本无效**，三层硬证据：

1. **信号不是弱，是过饱和**：AP 侧读到客户端 −10 dBm（正常 WiFi 约 −30~−60 dBm）。这是贴太近导致射频前端饱和，换更高增益天线只会更饱和，甚至更差。
2. **芯片物理上就是 1x1 单流**：`iw phy` 显示 `HT Max RX data rate: 72 Mbps`、`HT TX/RX MCS 0-7`，这是 WCN36xx（MSM8909 平台）802.11n 20MHz 单流的硬上限；换天线不会把单流变成 2x2 MIMO。72 Mbps 理论上限扣掉协议开销，实际 TCP 就是 33~34 Mbps 这一档。
3. **`Available Antennas: TX 0 RX 0` 是驱动未上报掩码，不是没接天线**：wcn36xx 老驱动的已知行为。若天线真脱落，信号会掉到 −80 dBm 级，不可能 −10 dBm——说明天线是在正常工作的。

**换天线唯一有意义的场景**：设备带 IPEX 外置天线座、且原天线断裂/接触不良（属修故障而非升级）；或从"贴脸测速"改为远距离/穿墙覆盖。对当前瓶颈无效。

**真正能提速的方向（按优先级）**：① 拉开距离 1~2 米（消除 −10 dBm 饱和，发方向 MCS4 有望回升到 MCS7，零成本）；② 保持 `ieee80211n=1`（已做，14→34 Mbps）；③ 若业务需长期超过 72 Mbps，只能换支持 2x2 MIMO / 5GHz 的设备——这颗芯片天花板无法用天线突破。

---

### 补充实测：设备 D / ufi001B（骁龙410，2026-12-04 追加）

又换了一台 **ufi001B（骁龙 410 / MSM8916）**，通过 **adb** 连接（序列号 `0123456789`）。系统不是 Android，而是 **HandsomeMod（OpenWrt 21.03，aarch64_cortex-a53）**。

**连接方式与特殊约束**：
- 设备管理走 `adb shell`（USB），不占网络；设备自带 AP `HandsomeMod_A2E8EA`（信道 1、`192.168.1.1/24`，密码现场提供）。
- **关键**：这台设备**没插 SIM 卡**，电脑一连上它的 AP 就失去互联网；而助手的工具回传依赖互联网。因此测速用**后台脚本**完成「连接→测速→写文件→自动断开恢复外网」，脚本见 `ufi001b_speedtest.ps1`，结果在 `ufi001b_speedtest_result.txt`。
- 连不上的根因：设备 `/var/run/hostapd-wlan0.psk` 是**空文件**（覆盖了 `wpa_passphrase`），把密码按 `00:00:00:00:00:00 <密码>` 写入该文件并重启 hostapd 后才能正常认证。（密码不记录）

**iperf3 安装**：设备无外网，opkg 装不了。从 OpenWrt archive 下载 `iperf3_3.10.1-1_aarch64_cortex-a53.ipk`（在 `.../packages/aarch64_cortex-a53/packages/` 目录），解出 `usr/bin/iperf3`（musl 静态依赖本机都有），用 `adb push`（需 `MSYS2_ARG_CONV_EXCL='*'` 防止 Git Bash 路径转换）推到 `/tmp/iperf3` 后运行，版本 3.10.1。

**测速结果**（电脑连设备 AP，电脑为 client）：

| 测试 | 结果 |
|---|---|
| 正向上传（电脑→设备） | **26.1 / 25.7 Mbits/sec** |
| 反向下载（设备→电脑 `-R`） | **2.37 / 2.10 Mbits/sec**（重传 2） |
| UDP 目标 30M | 实发 25.6M、接收 23.1M，丢包 **0%**，抖动 0.5ms |

设备 WiFi 同样是单流：`iw phy0` 显示 `HT Max RX data rate: 72 Mbps`、MCS 0-7（与 zu02 同款老芯片）。

**结论**：ufi001B **发方向（设备→电脑）只有 2.1 Mbps，是全设备里最慢的**；但收方向（电脑→设备）26 Mbps 正常、UDP 零丢包。这种极端不对称（26  down vs 2 up）比 zu02（34/17）更严重，指向骁龙 410 这颗老芯片/wcn36xx 驱动的**发射能力缺陷**，而非信号或天线问题。再次印证：瓶颈在设备侧无线芯片，换天线无效。

---

### 补充实测：设备 E / UFI001C（2026-12-04 追加）

又换了一台 **UFI001C**，同样通过 **adb** 连接（序列号同为 `0123456789`），但这台是 **Debian 13 (trixie)** / 内核 `6.19.0-rc6` / aarch64，hostname `4G-wifi`——和 UFI001B 的 OpenWrt 完全不同。

**设备现状（比前几台省事）**：
- 已预置 iperf3 3.18（`/usr/bin/iperf3`）、`iw`、`nmcli`、`dnsmasq`，无需再装。
- **已自带 AP**：NetworkManager 的 `WIFI` 配置以 `mode=ap` + `method=shared` 运行，SSID `4G-WIFI`、信道 4、`192.168.69.1/24`，DHCP 由 NM 的 dnsmasq 提供（`192.168.69.10~254`）。密码现场提供、不记录。
- USB 管理口 `usb0` = `192.168.68.1/24`，adb 走这里。
- `wwan0~7` 全 DOWN（未插卡/未拨号），**电脑连上 AP 会失去互联网**——仍用后台脚本方式测速（`ufi001c_speedtest.ps1`，结果 `ufi001c_speedtest_result.txt`）。脚本从环境变量读取密码，文件本身不含明文。

**测速结果**（电脑连设备 AP `4G-WIFI`，电脑为 client，`192.168.69.47`）：

| 测试 | 结果 |
|---|---|
| 正向上传（电脑→设备） | **25.0 / 24.5 Mbits/sec** |
| 反向下载（设备→电脑 `-R`） | **19.6 / 19.0 Mbits/sec**（重传 3） |
| UDP 目标 50M | 实发 25.3M、接收 25.0M，丢包 **0.58%**，抖动 0.94ms |

芯片同为单流：`HT Max RX data rate: 72 Mbps`、MCS 0-7，AP 发射功率 20 dBm。

**结论**：UFI001C 是**目前为止最均衡的一台**——正向 25 Mbps、反向 19 Mbps，双向差距仅约 1.3 倍（对比 UFI001B 的 26 vs 2.1、zu02 的 34 vs 17）。虽然芯片制式同为 1x1 单流、天花板一致，但它的**发方向没有明显塌陷**，说明这颗芯片的驱动/射频实现比前几台完整。UDP 仅 0.58% 丢包也说明链路质量好。

#### UFI001C 插 SIM 卡后的蜂窝状态（2026-12-04 追加）—— ✅ 完全正常上网

插入 SIM 卡后检查，**这台是四台里唯一蜂窝一次就通的**，不需要任何手工干预：

| 项目 | 状态 |
|---|---|
| SIM 卡 | 已识别（`active: yes`），IMSI `46002…`（已脱敏），ICCID `8986…`（已脱敏） |
| 运营商 | **中国移动 CHINA MOBILE**（46000 / 卡内 CMCC 46002） |
| 注册 | `registration: home`，`packet service: attached` |
| 制式/信号 | **LTE**，信号质量 **73%** |
| 数据连接 | `state: connected`，wwan0 拿到 `10.13.73.49/30`（网关 `10.13.73.50`，DNS `120.196.165.7` / `221.179.38.7`） |
| 默认路由 | `default via 10.13.73.50 dev wwan0 metric 700` |
| 实测上网 | ping 223.5.5.5 **0% 丢包**（RTT 51~172ms），HTTP 抓取成功 |
| 实测带宽 | 下载阿里云 Packages.gz 13MB，**1.44 MB/s ≈ 11.5 Mbps** |

**关键点**：
- NM 的 `modem` 连接（gsm 类型，autoconnect 开，`ipv4.method=auto`）自动完成拨号，APN 由卡自动下发（`gsm.apn` 为空但能连上）。
- ⚠️ **修正旧结论**：Mobian 的 `mobile-tweaks.conf` 给 MM 加的 `--test-quick-suspend-resume` **确实是隐患，不是无害的**。开机时它会引发 MM 100% CPU 死循环、永不恢复（详见 4.5 节）。已用 `/etc/systemd/system/ModemManager.service.d/override.conf` 覆盖去掉该参数。
- 开机时会有一次固件崩溃（`THIS IS INTENTIONAL RESET`，`sys_m.c:603`），**这是该固件的固有行为（每次开机约 36 秒必发生一次），不是故障**；复位后 MM 自行重试即可拨号，耗时约 1.5~2 分钟。
- 设备时钟开机时是 1970/错误时间（RTC 无电池），NTP 同步后即正确。
- **AP 与 4G 共享已开**：`ip_forward=1`，iptables 有 `nm-shared-wlan0`（192.168.69.0/24）和 `nm-shared-usb0`（192.168.68.0/24）的 MASQUERADE 规则——意味着连它 AP 的电脑/手机可以通过 4G 上网，这是完整的热点功能。
- 串号显示 `manufacturer: 1 / model: 0`、IMEI 早期读到全 0，是老固件（`UFI001CT 20211106`）未上报厂商信息所致，不影响功能。

---

## 五、交接检查清单

> 只列**还没做完或需要人决定**的项；已完成的附验证命令，不再当待办。

### 5.1 任何蜂窝问题的前三条

1. **先跑 `sudo ufi210-doctor`**。它一次覆盖：MM 二进制来源是否被顶回 1.24、MM 是否 probe 死循环（5 秒 CPU 采样）、
   `mmcli` 的 state/signal/packet、`/dev/wwan0qmi0` 与 `wwan0` 的 IP/默认路由、`bam-dmux: Failed to prepare RX DMA buffer`
   与 `Modem Initiated Reset` 内核指纹。有 FAIL 再往下查。
2. **绝不热重启 `remoteproc`**：`echo stop/start > /sys/class/remoteproc/*/state` 会让 BAM-DMUX 不再重建，
   `wwan0` 永久 `EINVAL`，只能整机重启。要重置就整机重启。
3. **看到 `ip-version-mismatch` 先怀疑 mux/BAM 通道**，不要去改 IP family —— 已实测无效。

### 5.2 逐机型验收

| 设备 | 判据 | 命令 |
|---|---|---|
| jz04 | MM 跑的是 `/opt/mm120`，modem connected | `ufi210-doctor`；`systemctl show ModemManager -p ExecStart` |
| zu02 | `zu02-4g` activated，`wwan0` 有 IP | `nmcli dev status`；`ip -4 addr show wwan0` |
| UFI-1_WAM_V1.13 | modem FAIL 属预期；WiFi 正常 | `ufi210-doctor`；`ufi210-modem status` |

### 5.3 待办

- [ ] 设备 A 是否需要恢复 Mobian 源（当前已禁用，备份在 `mobian.list.bak.20261204`）
- [ ] 本机 `known_hosts` 文件损坏，建议找时间清理
- [ ] 设备侧 hostapd + dnsmasq 的 AP 配置仍是临时的（`/tmp/hostapd-ufi.conf`、`/etc/dnsmasq.d/ufi210-ap.conf`，重启即丢）；
      如需长期用 AP，应固化成 systemd 服务，并务必带 `ieee80211n=1`（否则只跑 802.11g，14 Mbps vs 34 Mbps）
- [ ] zu02 反向吞吐偏低（~17 Mbps、MCS4、伴重传），需拉开距离复测，确认是否为近距离饱和
- [ ] UFI-1_WAM_V1.13 构建/发布已通，**实机刷写与首启验收待做**（刷写前确认 137 条 QCDT 与 4 GB 分区几何）
- [ ] UFI001B 的 iperf3 在 `/tmp`（重启丢失）；发方向仅 2 Mbps 是芯片/驱动瓶颈，不作为待修项
- [ ] 若将来 `apt upgrade` 动了 `mobile-tweaks-common` / `modemmanager`，复查 `/etc/systemd/system/ModemManager.service.d/`
      下的 drop-in 顺序（`zzz-ufi210-mm120.conf` 必须排最后）

### 5.4 已完成（保留验证方法，便于回归）

- [x] **jz04 4G 全自动**：MM 1.20.4 侧载 → 现已固化为构建项（`targets/jz04_v21.conf` 的 `MODEM_MANAGER_VARIANT=mm120`），
      重建 rootfs 即自带 `/opt/mm120` 与 `zzz-ufi210-mm120.conf`。回归：`ufi210-doctor` 首项 PASS + `mmcli -L` 有 modem。
- [x] **jz04 数据面**：`wwan0` 每次重拨自动拿 IP；手工 `qmicli --wds-start-network` 仍报 `InvalidOperation`，
      这是该固件手工接口缺陷，**不影响 MM 建连，不要再用它判断数据面死活**。
- [x] **jz04 SimAdmin 1.2.5**：4G 开关归它管，
      `curl -X POST http://127.0.0.1:3000/api/data -H "Content-Type: application/json" -d '{"active":true}'`（body 必须是 `active`）；
      手动 `nmcli con up` 会被它的 watchdog 断掉。
- [x] **UFI001C 蜂窝一次通**：插卡即 CMCC LTE、`wwan0` 自动拿 IP、AP 与 4G 共享已开；无需任何手工干预。
- [x] **「apt upgrade 后蜂窝消失」已修**（UFI001C）：根因是 Mobian 的 `mobile-tweaks.conf` 给 MM 加了
      `--test-quick-suspend-resume`，导致 probe 后 100% CPU 死循环；用 `/etc/systemd/system/ModemManager.service.d/override.conf`
      清空并重设 `ExecStart` 修复。详见附录 A.1。

### 5.5 回滚

- **jz04 MM**：把 `targets/jz04_v21.conf` 的 `MODEM_MANAGER_VARIANT` 置空后重建 rootfs；
  在设备上临时回滚可 `rm -rf /opt/mm120 && rm /etc/systemd/system/ModemManager.service.d/zzz-ufi210-mm120.conf && systemctl daemon-reload && systemctl restart ModemManager`
  （会退回系统 1.24，jz04 上会立刻进入崩溃循环，仅在验证时短暂使用）。
- **SimAdmin**：`systemctl disable --now simadmin simadmin-modem-recovery.timer`，再删 `/opt/simadmin` 与两个 unit，
  以及 `zz-simadmin-debug.conf`；删完确认 `systemctl show ModemManager -p ExecStart` 仍指向 `/opt/mm120`。

---

## 六、UFI-1_WAM_V1.13（4 GB eMMC）

2026-12-04 完成适配，设备可正常启动 Debian。

| 项目 | 值 |
|---|---|
| 板级 model | `UFI-1_WAM_V1.13` |
| target | `ufi-1-wam-v1.13` |
| DTB | `qcom-msm8909-ufi-1-wam-v1.13.dtb`（基于 zu02 的 DTS） |
| eMMC | 7,471,104 扇区（4 GB） |
| userdata | 3,667,152 扇区（zu02 为 3,766,239） |
| QCDT | 原厂 **137 条**（`QCDT_COUNT=137`、`QCDT_ALL_PLATFORMS=1`） |
| 内核 | server 变体，`cpuinfo_max_freq` 解锁到 1,267,200 Hz |
| modem | **不可用**（Android 下也无法注册） |
| IMEI | 不写入仓库，见第一章说明 |

### 6.1 三个容易踩的点

1. **QCDT 必须打原厂 137 条**。只打 1 条时 bootloader 找不到匹配的 DTB，会直接回落 fastboot。构建已按 target conf 处理。
2. **分区几何按 target 覆盖**。`SYSTEM/CACHE/USERDATA_PARTITION_SECTORS` 从 `targets/ufi-1-wam-v1.13.conf` 读取；
   `build_debian_cache.sh` 的 `LARGE_ROOTFS_SIZE` 由这三个值推导，不再写死 —— 所以单测断言的是推导关系而非固定数字。
3. **modem 不可用是硬件/固件层面的**：原厂 Android 下 signal 0、detached，不是 MM 版本或配置问题。
   已用 `ufi210-modem off` 屏蔽 `ufi210-mpss` / `ufi210-modem-prepare` / `ufi210-modem-register` / `ufi210-modem-time-sync` / `ModemManager`。

### 6.2 构建

```bash
TARGET=ufi-1-wam-v1.13 \
OUT_DIR=$PWD/out/mainline/trixie/ufi-1-wam-v1.13/debian-large-rootfs \
bash build.sh
```

### 6.3 首启验收

```bash
ufi210-doctor        # modem 项 FAIL 属预期；WiFi/USB/内核项应为 PASS
ufi210-modem status  # 确认 modem 服务链处于屏蔽态
```

server 内核实测：4 核 `openssl speed -multi 4 -evp sha256` 全部顶格 1,267,200 Hz，温度最高 64 °C（trip 75 °C），
16 KB 块合计约 168 MB/s（比 1.0944 GHz 的 152 MB/s 高约 13%）。`7z b -mmt4` 60 秒跑不完，不作为验收项。

---

## 附录 A、历史排查记录（按机型，结论可能已被推翻）

> 保留这些记录是为了**避免重复踩坑**，不是当前操作指引。每节开头标注适用机型与当前有效性。

### A.0.1（原 4.8，**当前结论**）jz04 4G 已打通：侧载 ModemManager 1.20.4（2026-12-04 16:20 完成，推翻 4.6）

> **结论先行**：不是内核缺陷，不是卡/天线/信号，也**不是 QRTR 通道不可用** —— 是 **ModemManager 1.24 的探测行为**与这版 2017 固件不兼容。把 MM 换成 **1.20.4**，同一条 `qrtr://0`、同一个内核，**4G 直接可用，重启全自动恢复**。

**做法：不装包、不降级系统、不编译，纯解包侧载到 `/opt`，删目录即回滚。**

设备上没有编译工具链（`gcc`/`meson`/`ninja`/`pkg-config` 全缺），内存仅 388 MB，源码编译不现实且会拉一堆 `-dev` 包污染系统。改用 Debian 12 的现成 armhf 二进制包：

```bash
# 1) 取 bookworm 的 MM 1.20.4 并解包（不经过 dpkg，不写入 /usr，不注册包）
mkdir -p /opt/mm120 /var/tmp/mmdl && cd /var/tmp/mmdl
curl -O https://deb.debian.org/debian/pool/main/m/modemmanager/modemmanager_1.20.4-1_armhf.deb
dpkg-deb -x modemmanager_1.20.4-1_armhf.deb /opt/mm120
rm -rf /var/tmp/mmdl          # 解包后 deb 可删

# 2) 依赖检查（系统自带 libmbim 1.32 / libqmi 1.36，满足 1.20 的要求 ≥1.26/≥1.30）
ldd /opt/mm120/usr/sbin/ModemManager | grep -i "not found"   # 应无输出
/opt/mm120/usr/sbin/ModemManager --version                   # 应打印 1.20.4
```

**systemd 覆盖配置**（`/etc/systemd/system/ModemManager.service.d/override.conf`）：

```ini
[Service]
ExecStart=
ExecStart=/opt/mm120/usr/sbin/ModemManager --test-plugin-dir=/opt/mm120/usr/lib/arm-linux-gnueabihf/ModemManager
```

```bash
systemctl daemon-reload && systemctl restart ModemManager
```

**两个必须知道的坑**：

1. **插件目录是编译期写死的**。直接跑 `/opt/mm120/usr/sbin/ModemManager`，它会去 `/usr/lib/arm-linux-gnueabihf/ModemManager` 加载 **1.24 的插件**，日志刷屏 `Plugin major version 5, 4 is required` + 一堆 `undefined symbol`，最后 `could not create manager: no plugins found` 直接退出。必须加 `--test-plugin-dir=` 指到 1.20 自己的插件目录。
2. **`BindPaths=` 方案不生效**。试过把 1.20 插件目录 bind 挂到系统插件目录上（`BindPaths=...:ro`），MM 依然加载到 1.24 插件。`--test-plugin-dir` 才是正解。
3. 1.20 与 1.24 的 `77-mm-qcom-soc.rules` **内容完全一致**，不需要换 udev 规则。

**验证结果**：

| 项目 | 结果 |
|---|---|
| `mmcli -L` | `/Modem/0 [QUALCOMM INCORPORATED]`（1.24 时永远为空） |
| MM 传输层 | `qrtr://0`（**不需要 `/dev/qrtr0`**，AF_QIPCRTR socket 即可） |
| modem 状态 | `connected` / `lte` / `CMCC` / `home` / `packet service: attached` |
| 信号 | 71~75%（RSRP 稳定） |
| `wwan0` 地址 | 首次 `10.135.55.91/29`，重启后 `10.7.78.214/30`（运营商每次重拨会变） |
| NM 连接 | `jz04-4g:gsm:activated:qrtr0`（`autoconnect=yes`、`retries=0/forever`、APN `cmnet`） |
| **MPSS 崩溃** | **`Excep` 计数 0**（1.24 时 11~22 秒一次、累计 28 次） |
| ping 223.5.5.5（`-I wwan0`） | 0% 丢包，RTT 42~274 ms |
| 4G 下行实测 | **554~879 KB/s ≈ 4.4~7 Mbps**（Cloudflare 5 MB / 10 MB 多次取样） |
| **冷重启** | **全自动**：1 分钟起来后 modem 已 connected、`jz04-4g` 已 activated、ping 通，无需任何人工操作 |

**为什么 1.24 崩、1.20 不崩**：两者都用 `libqrtr-glib` + `mm-qrtr-bus-watcher`，但 **1.24 把 QMI 探测请求集扩大了**（多了若干可选服务/属性查询）。这版 2017 MPSS 遇到其中某个请求就打印 `Excep :0:Exception detected` 并自复位。1.20 只发最基础的 DMS/WDS 查询，固件能吃下。**所以这是"程序探测强度 vs 固件容忍度"的问题，不是内核 QRTR 实现的问题。**

**回滚（30 秒，已备好）**：

```bash
rm -rf /opt/mm120
cp /root/override.conf.bak-noqrtr /etc/systemd/system/ModemManager.service.d/override.conf
#  ↑ 备份内容是旧的 --test-no-qrtr 配置
systemctl daemon-reload && systemctl restart ModemManager
```

**后续注意**：

- `/opt/mm120` 占用 5.8 MB。**不要 `apt upgrade modemmanager`**——升级后系统 1.24 仍在 `/usr/sbin`，但 override 指向 `/opt`，实际生效的还是 1.20，不会被打回；但如果有人手动改了 override 或清了 `/opt`，行为会回退到崩溃态。
- 系统里已装的 `modemmanager 1.24.0-1+deb13u1` **保持原样未动**，`dpkg -l` 状态正常。这是刻意设计：不制造包依赖冲突，随时可回滚。
- 若将来内核更新把 QRTR 行为改了、或换了新固件，可先尝试去掉 override 回到 1.24 验证是否已修复。
- 与 zu02 的区别：zu02 用 1.24 就正常（2015 固件更"宽容"），**不需要**这套侧载。两台不要混用同一份配置。

---

### A.0.2（原 4.9，**当前结论**）在 jz04 上安装 SimAdmin（2026-12-04 16:45）

**安装命令（官方，走 gh-proxy 加速）：**

```bash
curl -fsSL https://gh-proxy.com/https://raw.githubusercontent.com/3899/SimAdmin/main/install_latest.sh | sh -s -- --full
```

装好的是 **SimAdmin 1.2.5**（`branch=full`，`commit=9ea2d3c`），装在 `/opt/simadmin`，Web 前端在 `http://192.168.68.1:3000`，两个 systemd 单元：`simadmin.service` + `simadmin-modem-recovery.timer`。`--full` 额外装了 `unzip`、`psmisc`、`iptables`（`lpac` 因 armv7l 不支持被跳过）。

#### ⚠️ 坑 1（最严重）：安装器会悄悄把 MM 退回 1.24

安装日志里一句不起眼的 `Installed ModemManager debug override`，实际写入了：

```
/etc/systemd/system/ModemManager.service.d/zz-simadmin-debug.conf
[Service]
ExecStart=
ExecStart=/usr/sbin/ModemManager --debug
```

systemd 的 drop-in **按文件名字典序加载，最后一个 `ExecStart` 生效**。`zz-` 排在 `override.conf` 之后，于是 4.8 节辛苦配好的 1.20.4 被顶掉，机器退回 1.24 → `wwan0` 立刻没 IP。

**解法：再加一个排序更靠后的 drop-in**（已部署）：

```
/etc/systemd/system/ModemManager.service.d/zzz-ufi210-mm120.conf
[Service]
ExecStart=
ExecStart=/opt/mm120/usr/sbin/ModemManager --debug --test-multiplex-requested --test-plugin-dir=/opt/mm120/usr/lib/arm-linux-gnueabihf/ModemManager
```

`zzz-` > `zz-`，所以最终生效的是 1.20.4。保留 `--debug` 是因为 SimAdmin 的 VoLTE 身份/SMS 路径依赖它暴露的 `Modem.Command` 接口；`ExecStartPost` 那条 `SetLogging INFO` 仍由 `zz-` 提供，不受影响（`ExecStartPost` 是累加而非覆盖）。

**注意**：SimAdmin 每次启动都会检查并（重）写 `zz-simadmin-debug.conf`。因为我们的文件名排序永远在它之后，**重写也不影响结果**，无需反复修。

#### ⚠️ 坑 2：数据连接默认是关闭的

装完 `mmcli` 正常、modem `registered`，但 `wwan0` 没有 IP。SimAdmin 日志写得很直白：

```
Auto-connect completed result=Cellular data disabled by user, disconnected
Watchdog: data connection status=User disabled cellular data, not reconnecting
```

它把"是否联网"当成一个用户开关，默认关，watchdog 会**主动维持断开**（所以手动 `nmcli con up` 也会被它断掉）。

**打开方式（API，已验证）：**

```bash
curl -X POST http://127.0.0.1:3000/api/data \
  -H "Content-Type: application/json" -d '{"active":true}'
```

（body 必须是 `{"active":true}`，写成 `{"enabled":true}` 会 422）。也可以直接在 Web 界面点。这个状态**持久化**，断电重启后自动恢复联网。

返回的健康信息可直接当验收标准：

```json
{"active":true,"health":{"control_plane_connected":true,"data_plane_ready":true,
 "profile_active":true,"interface":"wwan0","has_address":true,"has_default_route":false}}
```

`has_default_route:false` 是正常的 —— WiFi（metric 600）优先，4G 是 metric 700 的兜底。

#### ⚠️ 坑 3：热重启 `remoteproc` 会毁掉 bam-dmux，只能整机重启

排查中为了清掉残留会话，我 stop/start 了 `4080000.remoteproc`。modem 确实重新枚举了、`mmcli` 也能看到 modem、MM 日志甚至显示 `connecting -> connected`，但 **`wwan0` 再也 UP 不起来**：

```
# ip link set wwan0 up
RTNETLINK answers: Invalid argument
```

NetworkManager 那边表现为：

```
link: change 4: flags: set 0x1/0x1 ([up] / [up])
rtnl: recvmsg: error message from kernel: Invalid argument (-22)
device (qrtr0): state change: config -> failed (reason 'config-failed')
```

原因：BAM 通道只在 **modem 首次加载**时初始化，单独重启 remoteproc 不会重建 BAM-DMUX 的 pipe。**只能整机重启恢复**（冷启动后 `wwan0` 立刻是 `UP,LOWER_UP`）。以后排查这台的蜂窝，**别再用 `echo stop/start > /sys/class/remoteproc/*/state`**，要重置就整机重启。

#### ⚠️ 坑 4：`ip-version-mismatch` 是症状，不是病根

排查时 MM 反复报：

```
couldn't start network: QMI protocol error (14): 'CallFailed'
verbose call end reason (2,231): [internal] ip-version-mismatch
```

看起来像"请求了 IPv6 但网络只给 IPv4"，但把 `ipv6.method` 改成 `disabled` **毫无效果**。真正原因是上面坑 3 的 bam-dmux 通道坏了 —— bearer 建不起来时代码路径会落到这个报错上，具有误导性。**看到 `ip-version-mismatch` 先怀疑 mux/BAM 通道，别急着改 IP family。**

#### 验收结果（整机重启后，全自动）

| 项目 | 结果 |
|---|---|
| `mmcli -L` | `/Modem/1 [QUALCOMM INCORPORATED]`（重启后索引变 1，属正常） |
| modem 状态 | `connected` / `lte` / `CMCC` / 73% / `attached` |
| `wwan0` | `UP,LOWER_UP`，自动拿 IP（本次 `10.8.16.149/30`，每次重拨会变） |
| ping 223.5.5.5（`-I wwan0`） | 0% 丢包，RTT 34~202 ms |
| 4G 下行 | **423~556 KB/s ≈ 3.4~4.4 Mbps** |
| MPSS 崩溃 | `Excep` = 0 |
| SimAdmin | `1.2.5` active，监听 `:3000`，watchdog 报 `Connected (data path: wwan0)` |
| **断电重启** | **`data.active` 持久化为 true，开机自动拨号，零人工干预** |

#### 与 zu02 的差异（重要）

zu02 上 SimAdmin 也把 `autoconnect` 设成 `no` 并接管拨号，但**没有**坑 1 的问题 —— 因为 zu02 用的是系统原生 1.24，SimAdmin 写的 `ExecStart=/usr/sbin/ModemManager` 正好和它一致，不会造成回退。**只有 jz04 这种侧载了 MM 的机器才会被顶掉。**

#### 卸载 / 回滚

```bash
systemctl disable --now simadmin simadmin-modem-recovery.timer
rm -rf /opt/simadmin /etc/systemd/system/simadmin.service \
       /etc/systemd/system/simadmin-modem-recovery.service \
       /etc/systemd/system/simadmin-modem-recovery.timer \
       /etc/systemd/system/ModemManager.service.d/zz-simadmin-debug.conf \
       /etc/systemd/system/ModemManager.service.d/zzz-ufi210-mm120.conf
systemctl daemon-reload
```

卸完记得确认 `systemctl show ModemManager -p ExecStart` 仍指向 `/opt/mm120`（`override.conf` 还在，会自动接管）。

---

---

### A.1（原 4.5）「apt upgrade 后重启，SIM 卡网络不见了」事件（2026-12-04）

> **适用机型：UFI001C（aarch64）**。结论仍然有效：`mobile-tweaks.conf` 的 `--test-quick-suspend-resume` 必须被 override 掉。
> UFI210 系列（jz04/zu02）没有这个包，不适用本节。

**现象**：`apt upgrade`（13:17，升级 systemd/udev 257.9→257.13、libc6、dnsmasq 等）后重启（13:29），蜂窝彻底消失——`wwan0` DOWN、无默认路由、`mmcli -L` 空、`nmcli dev status` 里没有 broadband 设备。

**排查路径与证据**：

1. `ps` 看不到 NM/MM 进程，但 `systemctl status` 显示 active —— 是 adb shell 的 `/proc` 命名空间受限，**别被 `ps` 骗，用 `systemctl status` 看主 PID**。
2. `systemctl status ModemManager` 暴露关键异常：**2 分 18 秒里烧了 2 分 16 秒 CPU**（100%），日志停在 `probe step: done` 之后，永远不出现 `creating modem`。
3. 内核日志锁定固件动作：
   ```
   [39.243] qcom-q6v5-mss 4080000.remoteproc: fatal error received:
             sys_m.c:603:THIS IS INTENTIONAL RESET, NO RAMDUMP EXPECTED, smp2p write ret =
   [39.247] remoteproc remoteproc0: crash detected: type fatal error → handling crash #1
   [39.287] wwan wwan0: port wwan0qmi0 disconnected
   [49.954] bam-dmux: Failed to prepare RX DMA buffer   ← 数据面 DMA 没重建成功
   ```
4. 绕过 MM 用 `qmicli` 直连验证，QMI 控制面是活的，但 **`--dms-get-operating-mode` 返回 `shutting-down`** —— 固件复位后停在关机态，所以 MM 找不到任何 modem 只能空转。

**根因（两层）**：

- **表层**：Mobian 的 `mobile-tweaks-common` / `mobian-tweaks-common` 包带 `/usr/lib/systemd/system/ModemManager.service.d/mobile-tweaks.conf`，把 MM 启动命令改成 `ModemManager --test-quick-suspend-resume`。这是给手机"睡眠唤醒后不漏接电话"设计的实验特性，对随身 WiFi 毫无意义，却会让 MM 在初始化后对 MPSS 做一次 suspend/resume 测试，把固件打崩后陷入 100% CPU 死循环，**永不恢复**。`apt upgrade` 后重启，是 MM/udev 版本变更让这个 drop-in 首次真正生效的时点。
- **底层**：该固件（`UFI001CT 20211106`）**每次开机约 36 秒必然 self-reset 一次**（`THIS IS INTENTIONAL RESET`）。这是固有行为，与 MM 无关（实测 MM 完全不运行时也照崩）。正常情况下 MM 重试即可恢复；但叠加 `--test-quick-suspend-resume` 后重试路径被毒化，就变成死循环。

**修复**（已落地，重启验证通过）：

```bash
mkdir -p /etc/systemd/system/ModemManager.service.d
cat > /etc/systemd/system/ModemManager.service.d/override.conf <<'EOF'
[Service]
ExecStart=
ExecStart=/usr/sbin/ModemManager
EOF
systemctl daemon-reload && systemctl restart ModemManager
```

`/etc` 下的 drop-in 字典序 `override.conf` > `mobile-tweaks.conf`，清空再赋值即可覆盖掉实验参数。**不要**直接改 `/usr/lib` 下的文件（升级会被还原）。

**修复后验证**：
- 重启 → 固件仍复位 1 次（固有行为）→ 约 1.5~2 分钟自动拨号 → `wwan0` 拿到 `10.71.111.67/29`、默认路由 `via 10.71.111.68`、ping 223.5.5.5 **0% 丢包（25~36ms）**、DNS 正常、`nmcli` 显示 `wwan0qmi0:connected:modem`。

**踩坑教训**：

- 看到蜂窝没了，**第一件事看 `systemctl status ModemManager` 的 CPU 时间**。CPU 跑满 = probe 死循环，不是"没插卡"也不是"信号问题"。
- 判断 modem 死活用 `qmicli -d /dev/wwan0qmi0 --dms-get-operating-mode`：`online` 说明固件活着；`shutting-down` 说明刚被复位、需要 `--dms-set-operating-mode=online`。
- 热重启 remoteproc（`echo stop/start > /sys/class/remoteproc/remoteproc0/state`）能救活 QMI，但 **qcom-soc 的辅助设备（smp2p/glink）不完整，MM 仍创建不出 modem**，只有完整 reboot 才行。
- 手动 `qmicli --wds-start-network` 在这个固件上不可靠：`start-network` 返回成功、后续 `get-current-settings` 全超时（WDS 服务缺陷），而且会跟 NM 抢通道导致 `endpoint hangup`。**别绕过 MM 手工拨号**，修好 MM 才是正路。
- 旧结论"`--test-quick-suspend-resume` 不是异常"是错的，已修正。

**开机耗时预期**：`adb` 约 45 秒可用，但**蜂窝要 1.5~2 分钟才起来**，期间看起来"没网"是正常的，别急着判定故障。

---


### A.2（原 4.6）jz04（ufi210 / MSM8909）蜂窝排查：MM 与内核的 QRTR 结构冲突

> **适用机型：jz04（MPSS 2017）。本节的根因判断已被 A.0.1 推翻，仅保留排查过程供参考。**
> 仍然有效的部分：不要用 `/dev/qrtr0` 判断通道可用性；不要靠 udev ignore 让 MM 放弃 qrtr 端口。

> 型号 `jz04`、主机名 `ufi210`、文档旧称"设备 B"，三者是同一台。MSM8909 / armv7l / Debian 13 / 内核 `7.0.0-msm8909` / 固件 `MPSS.JO.1.2.c3.5-00037-8909_GEN_PACK-1 [May 08 2017]`。

**现象**：`mmcli -L` 空、`wwan0/wwan1` 只有 link-local 无 IP、无默认路由（默认路由走 WiFi `192.168.137.1`）。SSH 管理口 `192.168.68.1` 正常。

**根因链（已实测确认）**：

1. **这个内核的 QRTR 是"半残"的**：`qcom_smd_qrtr` 驱动创建了 rpmsg 的 `IPCRTR` 通道，但内核**不提供 `/dev/qrtrN` 字符设备** —— `/proc/devices`、`/proc/misc`、`/sys/class/qrtr` 全部为空，模块目录里只有 `qrtr-tun.ko`、没有 qrtr 核心模块（核心是 built-in）。用户空间只能通过 `AF_QIPCRTR` socket 访问（所以 `qmicli -d qrtr://0` 能用，但 `/dev/qrtr0` 永远打不开）。
2. **MM 1.24 的 qcom-soc 插件坚持要 `/dev/qrtr0`**。它从 sysfs 扫出 8 个端口（`qrtr0`、`rpmsg_ctrl2`、`wwan0at0/at1`、`wwan0qmi0/qmi1`、`wwan0`、`wwan1`），把 `qrtr0` 当主 QMI 控制端口：
   ```
   [modem2] running setup for device 'qcom-soc'...
   [modem2] couldn't reset QMI port 'qrtr0' with data interface 'wwan0':
            /dev/qrtr0: No such file or directory
   ```
3. 每轮 setup 在这里失败并重试，过程中对固件发的请求让 2017 版 MPSS 报 `Excep :0:Exception detected` → 固件复位 → 端口断开 → MM 重新探测，**死循环**。本次累计 **28 次**崩溃，约每 11~22 秒一次。

**决定性验证**：

| 操作 | 结果 |
|---|---|
| 停掉 MM，观察 60 秒 | 崩溃计数纹丝不动（`crash=12` 保持），QMI 完全稳定 |
| 启动 MM | 崩溃计数立刻开始涨（12→14→17→20→23→25→28），`mmcli -L` 始终为空 |
| 后台跑 MM 抓 QMI 协议日志 | 卡在 `[qrtr0/qmi] current data format setup:`，之后 6 秒无进展 |

**结论：元凶是 MM，不是卡、天线、信号**。

**已修到的程度**：

- ✅ **控制面完全可用且稳定**。`qmicli -d /dev/wwan0qmi0 --dms-set-operating-mode=online` 后：
  ```
  Mode: 'online'
  Registration state: 'registered'
  PS: 'attached'
  Description: 'CMCC'   （信号 RSSI -65dBm / RSRP -100，比旧记录 -68dBm 更好）
  ```
- ❌ **数据面无法打通**。`--wds-start-network` 对所有参数组合一律返回 `QMI protocol error (70): InvalidOperation`：

  | 尝试 | 结果 |
  |---|---|
  | `apn=cmnet,ip-type=4` | InvalidOperation |
  | `apn=ctlte` | InvalidOperation |
  | `apn=cmnet,ip-type=6` | InvalidOperation |
  | `3gpp-profile=1` / `3gpp-profile=2`（qdp_profile） | InvalidOperation |
  | `qmi-network /dev/wwan0qmi0 start` | 同样 InvalidOperation |
  | `--wda-get-data-format` | `InvalidArgument`，**WDA 不支持** |
  | `--wds-bind-mux-data-port`（bam-dmux, mux-id 0/1） | 绑定命令返回成功，但随后 start 仍失败；带 `--client-cid` 复用会超时 |

  这套 2017 固件把标准 WDS 建连接口关掉了，而完整建连逻辑只有 MM 实现得了 —— MM 一跑就把固件打崩，形成闭环矛盾。

**试过但无效的手段（避免重复踩坑）**：

- udev 规则给 `IPCRTR` 打 `ID_MM_PORT_IGNORE`：属性确实写上了，**MM 照样创建 `qrtr0`**（它是按 sysfs 设备名扫的，不读该属性）。
- 给 `DATA5_CNTL` / `DATA6_CNTL` 打 ignore：无效，`qrtr0` 与它们无关。
- 解绑 `qcom_smd_qrtr` 让 IPCRTR 彻底消失：MM **仍然创建 8 个端口、仍然要 qrtr0**。
- 在固件已 online+registered 的稳定态下启动 MM：依旧崩（12→14），证明不是"固件状态不干净"导致。
- `modprobe qrtr`：返回成功但无设备节点（核心已 built-in，且不提供 misc 设备）。

**待评估方案（未执行）**：

- **降级 MM 到 1.20.4（Debian 12）**：MM 1.22+ 才强化 QRTR 处理，1.20 可能不碰 qrtr、改用 `wwan0qmi0`。需临时加 bookworm 源装 `modemmanager=1.20.4-1` + `libmm-glib0=1.20.4-1`，装完 `apt-mark hold`。**可回滚**，但依赖风险与不保证有效，本次未执行。

**当前设备状态（2026-12-04 14:20 收尾）**：

- `ModemManager` 已 **stop + disable**（`systemctl is-active` = inactive），**重启后不会自启，固件不会再被反复打崩**。
- modem 手动置 online 并稳定注册（`crash=28` 且不再增长）。
- `/etc/udev/rules.d/99-mm-ignore-rpmsg-qmi.rules` 试完已删除，`qcom_smd_qrtr` 的 IPCRTR 已 bind 回驱动，系统处于原始配置。
- WiFi 管理通道正常（`wlan0 192.168.137.5`，默认路由 `via 192.168.137.1`）。
- ⚠️ **若要恢复 MM**：`systemctl enable --now ModemManager`，但它会立刻重启崩溃循环。
- ⚠️ 重启设备后若需蜂窝控制面，需手工再跑一次 `qmicli -d /dev/wwan0qmi0 --dms-set-operating-mode=online`。

> ⚠️ **本节结论已被 4.8 节推翻，请以 4.8 为准（2026-12-04 16:20 追加）**
>
> 两个判断错了：
>
> 1. **"MM 1.24 坚持要 `/dev/qrtr0`，所以崩"** —— 错。MM 走的是 `AF_QIPCRTR` socket（日志里写作 `qrtr://0`），**从来不需要 `/dev/qrtr0` 这个字符设备**。`/dev/qrtr0` 打不开只是日志里一句噪音，不是崩溃原因。
> 2. **"MM 一跑就把 MPSS 打崩，形成闭环矛盾"** —— 错。MM **1.20.4 用同一条 `qrtr://0` 通道、同一个内核、同一版 2017 固件，崩溃计数全程为 0，并成功拨号上网**。崩固件的是 **1.24 新增的探测行为**，不是 QRTR 通道本身。
> 3. **"数据面 `--wds-start-network` 全 InvalidOperation，只有 MM 能建连"** —— 手工 qmicli 确实全失败，但**这不代表数据面不可用**：MM 1.20 是换了一条路径把 bearer 建起来的（它用 `--wds-bind-mux-data-port` 把连接绑到 bam-dmux 通道），`wwan0` 拿到 IP、ping 通、实测 554~879 KB/s。
>
> 教训：**先用不同版本的程序验证"是不是程序的问题"，再去推内核/固件。** 上一版把 MM 1.24 的行为当成了内核缺陷，多绕了一大圈。


### A.3（原 4.7）zu02（ufi210 第二台）4G 已打通：与 jz04 结论相反

> **适用机型：zu02（MPSS 2015、系统 MM 1.24）。结论仍然有效。**

> **2026-12-04 14:25 实测。zu02 与 jz04 不是同一台**：IMEI `8632…823`（已脱敏）、板级 `DW01 (ZU02_main_v1.1)`、固件 `MPSS.JO.1.0.c4-00060-M8909EAAAANVZM-1 [Sep 07 2015]`（比 jz04 的 2017 版更老）。**4G 数据面可用**。

**现象**：插入后 MM 为 `enabled + active` 却 `mmcli -L` 找不到 modem，`wwan0` DOWN，无默认路由。

**排查与关键发现**：

1. **这台 `remoteproc0` 是 WCNSS（WiFi），`remoteproc1` 才是 modem**（`4080000.remoteproc`）。~~jz04 上 modem 是 `remoteproc0`，索引不同~~ —— **该说法已作废（2026-12-04 16:20 复核）**：jz04 实测同样是 `remoteproc0=a204000.remoteproc`（WCNSS）、`remoteproc1=4080000.remoteproc`（MSS modem），两台索引一致。稳妥做法始终是先 `cat /sys/class/remoteproc/*/name` 按名字匹配，别记索引。
2. MM 日志显示**开机时它是成功的**：`06:23:54` 创建 modem0 → `06:24:01` 就 `registered` + `PS attached`（2 秒）。`06:25:20`（79 秒）端口 `connection broken`，之后才进入 `InvalidArgument` 重试循环。**这 79 秒断链在内核日志里一条记录都没有，不是固件崩溃**（全程 `Exception detected` 计数为 0，与 jz04 崩 28 次完全不同）。
3. **真正缺的是 NM 里没有 gsm 连接**：`nmcli connection show` 只有 `abs`（WiFi），没有任何 modem/gsm 配置，因此即使 MM 建好了 modem，也没有程序去拨号，`wwan0` 永远 DOWN。
4. 手工 `qmicli --wds-start-network` 同样报 `QMI protocol error (70): InvalidOperation`、`--wda-get-data-format` 报 `(48) InvalidArgument` —— **但这两个报错在本机是无害的**：MM 在开机路径上同样打印 `Couldn't setup data format: InvalidArgument` 和 `failed checking whether autoconnect is disabled: InvalidOperation`，却照样把数据连接拨通了。所以**不能用 jz04 的结论推断这台**。
5. **热重启 MM 不行**：`systemctl restart ModemManager` 后 MM 卡在 `creating modem with plugin 'qcom-soc' and 5 ports`（开机时是 7 个端口），永不出 modem。**必须整机冷启动**，开机路径才走得通。

**修复（已生效）**：

```bash
nmcli con add type gsm ifname "*" con-name zu02-4g apn cmnet
# autoconnect 默认开；重启后自动拨号
```

**验证结果（重启后全自动，无需人工干预）**：

| 项目 | 结果 |
|---|---|
| `mmcli -L` | `/Modem/0 [QUALCOMM INCORPORATED]` |
| NM 设备 | `wwan0qmi0:gsm:connected:zu02-4g` |
| 地址 | `10.123.90.88/28` + IPv6 `2409:895a:694:93e9::/64` |
| 默认路由 | `default via 10.123.90.89 dev wwan0 metric 700`（优先走 wlan0，metric 600） |
| ping 223.5.5.5（`-I wwan0`） | 0% 丢包，50~199 ms |
| DNS 解析 | 正常（`www.baidu.com`） |
| HTTP | `http_code=200` |
| 4G 下行实测 | **803 KB/s ≈ 6.4 Mbps**（清华镜像 16 MB 文件，20 s） |

**自动拨号由谁负责（2026-12-04 15:00 确认）**：

- 机上跑着用户自装的 **`simadmin`**（`/opt/simadmin/simadmin`，前端在 `http://192.168.68.1:3000`，有「设备网络 / DeviceNetwork」页），它带**数据连接控制与 watchdog**（二进制内含 `data connection and data path are already healthy`、`Watchdog: iptables rules detected; automatic flush`）。
- NM 里 `zu02-4g` 的 **`connection.autoconnect = no`**，就是这个控制接管的表现（避免 NM 与它抢拨号）。**开机的自动连接由 simadmin 负责，不依赖 NM autoconnect**；用户实测断电重启后能自动恢复。
- 因此**不要**再给这台加 NM autoconnect 或额外的开机拨号兜底服务（曾加过 `zu02-4g-autostart.service`，已按用户要求彻底删除），会与 simadmin 双重管理。
- 应急恢复命令（不用重启）：`nmcli con up zu02-4g`。
- ⚠️ `simadmin-modem-recovery.timer`（开机 90 s + 每 2 min）在“QMI 报 USIM ready 但 MM 无 SIM 对象”时会执行 `systemctl restart ModemManager`。**这台热重启 MM 会卡在 `creating modem with 5 ports`**，脚本只试一次就放弃，所以该分支一旦触发会留下“4G 一直不通”的状态，只能整机重启恢复。
- ⚠️ `zz-simadmin-debug.conf` 把 MM 启动参数改成 `--debug`，日志量大（含每次信号/短信轮询）；功能无害，排查完可去掉。

**两台 ufi210 的差异结论**：jz04（2017 固件）在 MM 1.24 下一启动就把 MPSS 打崩、数据面全灭；zu02（2015 固件）用 MM 1.24 完全正常。**同一套 MM + 同一个内核，差异只来自 MPSS 固件对 QMI 探测请求的容忍度** —— 2017 版更脆。注意这**不是**"jz04 数据面不可用"：换成 MM 1.20.4（探测请求更少）后 jz04 数据面完全正常，见 4.8。**固件脆 ≠ 硬件/内核坏。**

~~**这套配置可反向验证 jz04**~~ → **已验证成功（2026-12-04 16:20）**：按这个思路在 jz04 上建了同款 gsm 连接（`jz04-4g`，APN `cmnet`，`autoconnect=yes`）+ 换 MM 1.20.4，4G 一次打通、冷重启全自动恢复。详见 4.8。

**CPU / 调频实测（2026-12-04 14:48）**：4×Cortex-A7（MSM8909），`cpufreq-dt` + `schedutil`，OPP 只有 6 档：**200 / 400 / 533 / 800 / 998 / 1094.4 MHz**（`cpuinfo_max_freq=1094400`，即这颗 A7 在本内核的上限，无法再往上推）。
- 频率变化是真的：`powersave` → 199999，`performance` → 1094400，`userspace` 写 399999 生效；`time_in_state` 显示真实驻留，空载 10 秒内 200 MHz 占 48%、1094 MHz 占 43%，切换 313 次/10s（schedutil 抖动大）。
- 算力：单核 SHA256（16 KB 块）满频 **37.99 MB/s**，降到 200 MHz 为 **6.70 MB/s**，比值 5.65×，与频率比 5.47× 吻合 → 证明降频真实生效；4 进程并行各 38 MB/s、合计 ~152 MB/s，线性扩展，无互相抢核。
- 满负载 4 核全跑 1094 MHz，温度 68~70 °C，**不降频**（trip point 75 °C / 100 °C，仍有约 5 °C 余量）。

**共享上网现状（未配置）**：`net.ipv4.ip_forward = 0`；`nft` 只有 `table inet ufi210_firewall` 的 `input` 链（拦截非 usb0/wlan0 的 22/5555 端口），**没有 forward 链、没有 masquerade**；系统没装 `iptables`。若要让 AP 下的客户端走 4G，需补 `ip_forward=1` + nft 的 `forward accept` 与 `postrouting masquerade`（或用 NM shared 模式接管）。

---

---

## 附录 B、手工步骤 → 仓库脚本对照

现场不要再照抄历史命令，按下表用仓库里的东西：

| 原来的手工操作 | 现在的位置 |
|---|---|
| 解包 `modemmanager_1.20.4-1_armhf.deb` 到 `/opt/mm120` | `targets/jz04_v21.conf` 的 `MODEM_MANAGER_VARIANT=mm120`，`build_debian_cache.sh` 构建时自动下载、校验 sha256 并解包 |
| 手写 `zzz-ufi210-mm120.conf` | `patches/modem-mm120/zzz-ufi210-mm120.conf`，仅 mm120 变体安装 |
| 判断 MM 是否被 SimAdmin 顶回 1.24 | `ufi210-doctor` 的 `MODEM MANAGER BINARY` 项 |
| `systemctl disable --now` 一串 modem 服务 | `ufi210-modem off` / `on` / `status` |
| 手敲 `mmcli` / `ip` / `dmesg` 逐项排查 | `ufi210-wwan-diagnose`（详细）或 `ufi210-doctor`（结论化） |
| 手工 `qmicli --wds-start-network` 拨号 | 不要用，见 A.2；由 MM + SimAdmin 负责 |
| 手工 `dd` 写 boot 分区 | `ufi210-kernel-image` deb 的 `postinst`（含型号校验与 `.prev` 回滚） |
| 手工解包 QCDT / 逐条拼 DTB | `build_stock_qcdt.py` + `targets/<target>.conf` 的 `QCDT_COUNT` / `QCDT_ALL_PLATFORMS` |
| 手工起 hostapd AP | 仍是临时方案，见 5.3 待办 |

