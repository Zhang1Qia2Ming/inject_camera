# PCIe → DDR → MIPI 三路 UYVY422 注入全流程报告

> 工程：`zu4_pcie_gmsl_tx1rx1_6gloop`
> 工具版本：Vivado / Vitis 2020.2
> FPGA：XCZU4EV-SFVC784-2-I
> 当前格式：3840×2160 packed UYVY422，三路物理输出30 Hz
> 文档状态：服务器→PCIe→注入卡→GMSL→ThorA NvSIPL三路实测通过；D10 上升沿、C2H 授时、许可联合发布和槽锁见第 3.3、10.5、10.7 节
> 最后验证时间：2026-11-09（自由运行稳定性）；D10 门控与串口行为更新于 2026-11-18；C2H 授时、许可和槽锁更新于 2026-11-25

本文只描述当前UYVY422主版本。RAW12历史架构、二次ISP实验和早期首拍问题
保留在同目录《PCIe → DDR → MIPI 三路注入全流程报告》中，不在本文重复展开。

现场逐步操作以《Sensor8-UYVY全链路验证手册》为准；本文重点回答系统为何
这样设计、每一层如何工作、时序如何衔接，以及结论由哪些证据支持。

## 0. 当前进度与结论

### 0.1 已经打通的链路

```text
MCAP中的三路H.265
  → ffmpeg解码为3840×2160 packed UYVY
  → pcie_uyvy按三路30 Hz节拍发送
  → XDMA H2C0 / H2C1 / H2C2
  → PCIe Gen3 x4
  → lane_inject_uyvy首拍缓存和行边界适配
  → 三路VDMA S2MM
  → Zynq DDR三帧循环缓冲
  → 三路VDMA MM2S
  → 128→64 bit UYVY gearbox
  → mipi_gen_uyvy 64→96 bit PG260像素打包
  → CSI-2 DT=0x1E、WC=7680、2166行
  → MAX96717 / GMSL2 / MAX96712
  → ThorA NvSIPL ICP
  → Sensor8 / Sensor10 / Sensor11
```

### 0.2 当前验收结论

- PCIe Endpoint：`10ee:9034`，XDMA驱动；
- PCIe链路：8.0 GT/s、x4；
- 三路CSI-2：YUV422 8 bit，`DT=0x1E`；
- 每个长包：`WC=7680`字节；
- 每帧：2160行图像，加顶部2行和底部4行EBD，共2166行；
- 三路NvSIPL物理接收约30 fps；
- Sensor8单路完成10分钟稳定性验证；
- Sensor8/10/11完成三路30分钟稳定性验证；
- ICP capture timeout、bad input、CRC和frame discontinuity计数均为0；
- 独立ICP消费者可以把三路图像发布为动态MJPEG；
- 网页预览主动限频约10 fps，停发后FPS归零，恢复发送后自动恢复。

### 0.3 当前没有宣称的能力

- 生产`camera_service`的NvSciStream、Img2D和H265网页发布尚未完成验收；
- `physical_sync` 与 `hardware_fsync` 仍为 `NOT_RUN`。D10 上升沿已经参与放行，本文不把它写成 Thor/NvSIPL 曝光级同步通过；
- 2026-11-25 22:13 这轮联合播放的 `thor_nvsipl` 为 `NOT_RUN`。第 16 节的 NvSIPL 稳定性仍是 2026-11-09 的证据，没有记入这轮；
- 七路流式注入尚未实现。Sensor4–7 只在主机上排程，不写 H2C；
- 当前三路上位机仍会预加载部分无压缩UYVY帧，不适合直接扩展到七路。

### 0.4 参考媒体

- 三路实时预览截图（语雀“当前进度”章节）：
  <https://hellobike.yuque.com/lf77a5/project_doc/frbttx7w5oibdslt#qLHL4>
- 三路动态预览实测视频：
  <https://hellobike.yuque.com/attachments/yuque/0/2026/webm/63416164/1794205943052-481e9eee-3dfa-4d5a-8f73-6620edb25857.webm>

视频用于直观看画面；链路是否通过仍以本文中的寄存器、帧率和错误计数为准。

## 1. 为什么当前主版本选择UYVY422

### 1.1 MCAP里不是原始Sensor RAW

MCAP三路相机topic保存的是H.265码流。解码后得到8 bit YUV/RGB域图像，它们
已经经历过相机ISP处理，不再包含原始OX08D Bayer采样值。

RAW12历史方案把解码后的RGB重新采样成BGGR，再让ThorA把它当成OX08D RAW12
进入ISP。这种方案能验证链路，但会产生二次ISP：

```text
原相机ISP
  → H.265
  → RGB
  → 人工合成Bayer
  → ThorA ISP再次处理
```

二次ISP会改变颜色、锐度、噪声、动态范围和编码复杂度。UYVY版本直接传输
已经处理过的YUV像素，不再把它伪装成Bayer，因此更符合当前MCAP数据性质。

### 1.2 UYVY与YUV420、NV12的区别

- YUV422：每两个水平像素共享一组U/V，平均每像素16 bit；
- UYVY422：packed顺序为`U,Y0,V,Y1`；
- YUV420：水平和垂直方向都降低色度采样，平均每像素12 bit；
- NV12：YUV420的一种两平面布局，先连续Y平面，再交错UV平面。

当前注入链路使用的是packed UYVY422，不是NV12，也不是RAW12。

### 1.3 为什么CSI-2使用DT=0x1E

CSI-2数据类型`0x1E`表示YUV422 8 bit。MAX96717的datatype映射、PG260
CSI-2 TX配置和ThorA HIL Query必须一致，否则即使MIPI时钟存在，接收端也会
把长包解释成错误格式或直接报BAD_INPUT。

## 2. 整体系统架构

```mermaid
flowchart LR
    subgraph HOST["Linux服务器"]
        MCAP["MCAP / H.265"]
        CONV["mcap_to_uyvy.py<br/>ffmpeg uyvy422"]
        F0["TX1 UYVY<br/>10 Hz源"]
        F1["TX2 UYVY<br/>30 Hz源"]
        F2["TX4 UYVY<br/>10 Hz源"]
        APP["pcie_uyvy<br/>三路线程/30 Hz"]
        XDMA["XDMA驱动"]
        MCAP --> CONV
        CONV --> F0
        CONV --> F1
        CONV --> F2
        F0 --> APP
        F1 --> APP
        F2 --> APP
        APP --> XDMA
    end

    subgraph PCIE["PCIe Gen3 x4"]
        H0["H2C0"]
        H1["H2C1"]
        H2["H2C2"]
    end

    subgraph PL["Zynq UltraScale+ PL"]
        L0["lane_inject_uyvy 0"]
        L1["lane_inject_uyvy 1"]
        L2["lane_inject_uyvy 2"]
        V0["VDMA0<br/>S2MM/MM2S"]
        V1["VDMA1<br/>S2MM/MM2S"]
        V2["VDMA2<br/>S2MM/MM2S"]
        GEN["mipi_gen_uyvy<br/>EBD + 96 bit打包"]
        CSI0["CSI-2 TX1"]
        CSI1["CSI-2 TX2"]
        CSI2["CSI-2 TX4"]
    end

    subgraph DDR["PS DDR"]
        D0["Lane0 三帧槽"]
        D1["Lane1 三帧槽"]
        D2["Lane2 三帧槽"]
    end

    subgraph GMSL["GMSL2"]
        SER["3×MAX96717"]
        DES["ThorA MAX96712"]
    end

    subgraph THOR["ThorA"]
        SIPL["NvSIPL ICP<br/>Sensor8/10/11"]
        PREVIEW["独立MJPEG预览<br/>约10 fps"]
    end

    XDMA --> H0 --> L0 --> V0
    XDMA --> H1 --> L1 --> V1
    XDMA --> H2 --> L2 --> V2
    V0 <--> D0
    V1 <--> D1
    V2 <--> D2
    V0 --> L0
    V1 --> L1
    V2 --> L2
    L0 --> GEN
    L1 --> GEN
    L2 --> GEN
    GEN --> CSI0
    GEN --> CSI1
    GEN --> CSI2
    CSI0 --> SER
    CSI1 --> SER
    CSI2 --> SER
    SER --> DES --> SIPL --> PREVIEW
```

三路在H2C、VDMA、DDR帧槽和CSI TX层面独立。共享的是PCIe链路、PS DDR
带宽和上位机CPU/内存资源。

## 3. 为什么仍然需要经过DDR

### 3.1 DDR不是CSI-2协议强制要求

理论上可以把PCIe H2C数据通过异步FIFO直接送入CSI-2 TX。但Linux写PCIe是
突发行为，而MIPI在一帧开始后要求稳定、连续地推进像素和行。两者直接连接会
把Linux调度、XDMA描述符和PCIe流控抖动直接传到MIPI。

### 3.2 DDR承担的职责

1. **完整帧缓存**：一帧完整写入后才允许读侧发送；
2. **速率解耦**：主机突发写，MIPI匀速读；
3. **时钟域隔离**：H2C写时钟与像素时钟分离；
4. **三路独立**：一路停止不冻结另外两路；
5. **背压吸收**：CSI `tready`短暂停顿不破坏已经缓存的帧；
6. **可观测性**：可以分别检查H2C、S2MM、DDR、MM2S和CSI。

### 3.3 为什么每路三个帧槽

三个槽分别容纳：

- 一个正在由MIPI读取；
- 一个已经写完等待发送；
- 一个正在由主机写入。

它比单缓冲和双缓冲提供更大的跨时钟域与调度余量。代价是DDR占用增加。

2026-11-25 起，`frame_slot` 用四个状态把读写隔开：`EMPTY`、`WRITING`、`FULL`、`READING`。写指针只能进入 `EMPTY` 槽，读指针只能取 `FULL` 槽。正在读的槽不可写，正在写的槽不可读，写指针不能比读指针多绕一圈。没有完整帧时丢掉这个上升沿，不重复上一帧。A53 仍把读写通道指到同一组三个地址，`EnableSync` 保持关闭；槽锁由 `wr_ready` 和 `frame_ok` 实现，不靠逐行核对像素。

2026-11-25 冷启动后的播放中，同一时刻的一路画面肉眼看没有上下帧交错。这是槽锁的观察结果，不把 `hardware_fsync` 或 `physical_sync` 记成通过。

## 4. UYVY数据合同

### 4.1 主机有效图像

```text
宽度                 3840 pixel
有效高度             2160 line
像素格式             UYVY422
字节顺序             U,Y0,V,Y1
每两个像素           4 bytes
每行                 3840×2 = 7680 bytes
每帧                 7680×2160 = 16,588,800 bytes
128 bit beat/行       7680/16 = 480
```

这些常量由`host/frame_format.h`和
`vitis/iic_test/src/video_format.h`共同约束。

### 4.2 CSI-2线上帧结构

ThorA HIL配置要求两条顶部EBD行和四条底部EBD行：

```text
line 1..2       顶部EBD
line 3..2162    2160行图像
line 2163..2166 底部EBD
```

六条EBD行和图像行在线上都使用：

```text
DT = 0x1E
WC = 7680
H_ACTIVE = 960个64 bit beat
H_TOTAL = 2274个发生器时隙
V_ACTIVE = 2166行
V_TOTAL = 2200行
```

因此：

- DDR只保存2160行图像；
- `mipi_gen_uyvy`在发送时插入6行EBD；
- ThorA接收的完整帧是3840×2166；
- 应用取图时裁掉顶部2行和底部4行。

### 4.3 为什么不能把EBD当成RAW12

997 HIL台架抓取证明，NvSIPL接收格式为
`VI_PIXFMT_FORMAT_T_U8_Y8__V8_Y8`。六条EBD行也是有效UYVY字节，每行
7680字节，不能按RAW12重新解释。

参考文件：

```text
project_1.srcs/sim_1/new/997_EBD_REFERENCE.md
project_1.srcs/sim_1/new/997_sensor8_ebd_u16.mem
project_1.srcs/sources_1/new/997_uyvy_reserved_64.mem
```

## 5. MCAP到UYVY的转换

### 5.1 三路topic

转换器从MCAP提取三路H.265：

```text
/sensor/camera_forward_far/orig/h265
/sensor/camera_forward_wide/orig/h265
/sensor/camera_backward/orig/h265
```

输出文件：

```text
host/frames_uyvy/tx1_forward_far.uyvy
host/frames_uyvy/tx2_forward_wide.uyvy
host/frames_uyvy/tx4_backward.uyvy
```

### 5.2 转换命令

```bash
cd /data/work/gmsl_4ev/code/mipi_gmsl/zu4_pcie_gmsl_tx1rx1_6gloop

python3 host/mcap_to_uyvy.py \
  /path/to/input.mcap \
  host/frames_uyvy
```

`mcap_to_uyvy.py`调用统一转换器，ffmpeg输出`uyvy422` rawvideo。UYVY路径
不经过RGB和Bayer重建。

### 5.3 输出校验

```bash
python3 - <<'PY'
from pathlib import Path
frame = 3840 * 2160 * 2
for path in sorted(Path("host/frames_uyvy").glob("*.uyvy")):
    size = path.stat().st_size
    print(path, "frames=", size // frame, "remainder=", size % frame)
PY
```

`remainder`必须为0。当前素材帧数为：

```text
tx1_forward_far   398帧，约10 Hz源
tx2_forward_wide 1198帧，约30 Hz源
tx4_backward     400帧，约10 Hz源
```

## 6. 上位机三路发送与时间轴

### 6.1 物理输出统一为30 Hz

三路MIPI物理链路均工作在30 Hz：

- 10 Hz源：每个源帧连续发送3次；
- 30 Hz源：逐帧发送。

这会恢复约40秒的内容时间轴，不会把10 Hz素材三倍速播放。

### 6.2 固定比例加载

32 GB服务器无法同时预加载约33 GB的三路完整UYVY文件。旧实现分别按文件
大小截取相同比例，曾加载`210/634/211`帧，对应输出循环
`630/634/633`帧。每次回卷都产生3～4帧差，运行越久越不同步。

当前实现计算统一逻辑周期：

```text
lane0 / lane1 / lane2 = N / 3N / N
统一输出周期          = 3N帧
```

一次实测加载`212/636/212`帧，统一周期636帧。运行约39分钟后三路都到达
约65940帧，计数一致，证明不同回卷长度造成的累积漂移已经消除。

实现和测试：

```text
host/synchronized_load_plan.h
host/test_synchronized_load_plan.cpp
host/triple_sender.h
Git commit acf098a
```

### 6.3 发送命令

```bash
./host/pcie_uyvy \
  host/frames_uyvy/tx1_forward_far.uyvy \
  host/frames_uyvy/tx2_forward_wide.uyvy \
  host/frames_uyvy/tx4_backward.uyvy
```

程序加载大文件可能需要1～3分钟。开始发送后应持续看到：

```text
lane 0 frames 30
lane 1 frames 30
lane 2 frames 30
```

### 6.4 当前同步边界

固定比例保证素材帧索引在相同逻辑周期回卷，三路线程仍由 Linux 调度。
DDR→MIPI 的启动许可来自 D10 上升沿，见第 10.5 节。主机写入和雷达发送跟
这条沿对齐，见第 10.7 节。内容时间轴对齐和曝光级同步是两件事，后者不在
本文验收范围内。

## 7. PCIe与XDMA

### 7.1 固定合同

```text
Root Port       0000:00:1c.0
Endpoint        0000:04:00.0
Vendor/Device   10ee:9034
目标速度        8.0 GT/s
目标宽度        x4
H2C设备         /dev/xdma0_h2c_0..2
XDMA AXIS宽度   128 bit
AXIS时钟        250 MHz
```

### 7.2 恢复脚本

```bash
cd ~/zhang
sudo ./recover_pcie_inject.sh
```

脚本执行：

1. 拒绝在`pcie_raw12`或`pcie_uyvy`运行时复位；
2. 卸载旧XDMA驱动；
3. 移除Endpoint；
4. 把Root Port目标速度设为Gen3；
5. 执行Secondary Bus Reset；
6. rescan并定向retrain；
7. 以`h2c_timeout=3`加载XDMA；
8. 检查8.0 GT/s、x4和三个H2C节点。

如果rescan后Endpoint仍不存在，说明链路训练没有成功，仅重复`insmod`不能
解决问题，应检查PL DONE、SD镜像、PERST和注入卡复位状态。

## 8. DDR与VDMA

### 8.1 VDMA参数

UYVY构建使用：

```text
VSIZE       2160
HSIZE       7680
STRIDE      7680
frame store 3
```

DDR不保存6条EBD行；EBD由PL在读出后插入。

### 8.2 VDMA寄存器地址

```text
VDMA0 0x80000000
VDMA1 0x80020000
VDMA2 0x80030000
```

### 8.3 三路帧槽地址

单帧大小：

```text
16,588,800 bytes = 0x00FD2000
```

每路三个槽，lane stride：

```text
49,766,400 bytes = 0x02F76000
```

地址分配：

```text
Lane0: 0x10000000 0x10FD2000 0x11FA4000
Lane1: 0x12F76000 0x13F48000 0x14F1A000
Lane2: 0x15EEC000 0x16EBE000 0x17E90000
```

### 8.4 带宽

三路30 Hz有效载荷：

```text
16,588,800 × 30 × 3 = 1.492992 GB/s
```

DDR至少经历一次写入和一次读出：

```text
最低DDR有效搬运量 ≈ 2.985984 GB/s
```

实际还包含AXI突发、仲裁和刷新开销。

## 9. PL写入时序

### 9.1 为什么需要首拍缓存

VDMA S2MM等待fsync后才拉高ready，而XDMA通常要看到ready才正式发送第一拍。
若直接互连，会形成互等。

`lane_inject_uyvy`处理流程：

1. 在`H2C_IDLE`捕获第一拍128 bit数据；
2. 立即产生S2MM fsync；
3. 等待16个H2C时钟周期；
4. 在`H2C_FIRST`送出缓存的第一拍；
5. 转入`H2C_STREAM`直通其余数据；
6. `h2c_line_adapt`按每行480拍生成行TLAST；
7. 2160行完成后发布完整帧。

```mermaid
sequenceDiagram
    participant Host
    participant XDMA
    participant Lane as lane_inject_uyvy
    participant S2MM
    participant DDR

    Host->>XDMA: write(16,588,800 bytes)
    XDMA->>Lane: 第一拍128 bit
    Lane->>Lane: 缓存第一拍
    Lane->>S2MM: fsync脉冲
    S2MM-->>Lane: ready
    Lane->>S2MM: 缓存第一拍
    loop 480拍×2160行
        XDMA->>Lane: H2C AXIS
        Lane->>S2MM: 行边界适配后的AXIS
    end
    S2MM->>DDR: 完整写入一个帧槽
    Lane->>Lane: wr_done并发布frame_ok
```

短包或非整帧write不能用于验证；它可能使状态机停在帧内，必须复位恢复。

## 10. DDR读出与CSI-2发送时序

### 10.1 128→64 bit gearbox

VDMA MM2S每拍输出128 bit。`uyvy_gearbox`依次输出低64 bit和高64 bit，
保持内存中的字节顺序：

```text
U0 Y0 V0 Y1 U2 Y2 V2 Y3
```

每个64 bit beat包含4个像素。

### 10.2 64→96 bit PG260打包

PG260配置为4 pixel、MAX_BPC=8、96 bit AXIS。有效像素占低64 bit，其余
32 bit补0。`pack_uyvy_axis`按PG260要求排列Y/U/V分量。

### 10.3 TUSER与TLAST

每行：

```text
DT         tuser输入[69:64] = 0x1E
WC         tuser输入[63:48] = 7680
TLAST      第960个64 bit beat
frame SOF  第一行第一拍
```

AXIS subset converter保持96 bit数据，并把输入DT字段重映射到PG260
`TUSER[6:1]`。当前BD的subset converter是12 byte输入、12 byte输出，
`TDATA_REMAP=tdata[95:0]`。

### 10.4 一帧发送

```mermaid
sequenceDiagram
    participant Slot as frame_slot
    participant MM2S
    participant Gear as uyvy_gearbox
    participant Gen as mipi_gen_uyvy
    participant CSI as PG260 CSI-2 TX

    Slot->>MM2S: fsync
    MM2S->>Gear: 128 bit图像数据
    Gear->>Gen: 64 bit/4 pixel
    Gen->>CSI: 2条顶部EBD行
    loop 2160行图像
        Gen->>CSI: DT=0x1E, WC=7680
    end
    Gen->>CSI: 4条底部EBD行
    Gen->>Slot: frame_done
```

### 10.5 D10 上升沿与完整帧

域控 MAX96712 的 MFP8 经飞线接到 Zynq D10，电平约 1.8 V，约 29.999 Hz，
占空比约 50%。D10 是 LVCMOS18。这一路上升沿是 tx1、tx2、tx4 三路的共同
发送许可，接在各路 `frame_start` 之前。它不驱动 VDMA `mm2s_fsync`，也不
接到 XDMA `usr_irq`。`usr_irq_req` 固定为 0。雷达发送时刻使用同一条
`edge0`，见第 10.7 节。

`frame_ok` 是电平，不是沿，也不是逐行像素检查。它表示读指针即将使用的槽
处于 `FULL`。正在读当前槽时，只有另一槽已经 `FULL`，`frame_ok` 才为 1。
上升沿到来时采样这个电平：

- 该路空闲且 `frame_ok=1`：这一拍启动 DDR→MIPI；
- 该路空闲且 `frame_ok=0`：丢掉这一拍，不保留这个沿，不重复上一帧；
- 该路正在发送：这一拍锁存一次。当前帧走到帧尾时，若下一帧已经完整，立刻
  开始；否则清掉锁存，等下一个上升沿。同一帧内的多个沿只算一次，不连发。

开关本身从 0 变到 1 不产生许可脉冲。D10 已经为高时打开开关，要等下一个
真实上升沿。`fsync_stop` 之后不再发新脉冲；正在发送的帧走到帧尾后停住。
三槽写满后，主机的第四次 `write()` 会堵住，这和外部沿缺失是同一条规则。

主机写完一帧大约 12 到 16 毫秒，方波周期大约 33.3 毫秒。三槽互斥之后，
目标槽不是 `EMPTY` 时 H2C `tready` 为低，这一拍可能被丢掉，不把半帧当成
可发送帧。冷启动或某一次写晚了，只丢掉那一拍；下一拍槽里已有完整帧，照常
发送。把沿留住或补发旧帧会改变已约定的丢拍规则。

### 10.6 串口开关

PS UART0，115200 8N1。VDMA 和加解串器状态只在初始化打印一次。之后主循环
只做两件事：收命令，以及每 3 秒看一次方波。

方波计数读 `0x80040004`，统计的是开关之前的 D10 上升沿。连续 3 秒计数为 0
打印 `[error] fsync missing`，故障持续则每 3 秒再打一行。有沿则每 3 秒打印
`everything is ok`。因此 `fsync_stop` 关上内部开关后，只要管脚上还有方波，
串口仍报 `everything is ok`。

命令以 CR 或 LF 结束。单独的 CR/LF 忽略，避免 `\r\n` 应答两次。超过 31 个
字符的一行打印 `unknown command`。

```text
fsync_start   写 0x80040000 = 1，应答 fsync started
fsync_stop    写 0x80040000 = 0，应答 fsync stopped
其他非空行    应答 unknown command
```

复位后开关默认接通，不输入 `fsync_start` 也可以回灌。

写通道必须允许地址和数据分拍到达。Zynq AXI 交叉开关可以把 `AW` 和 `W`
拆开握手。从机若要求两路在同一拍都有效，`BVALID` 不会出现，
`Xil_Out32(0x80040000)` 不返回，应答和 3 秒心跳一起停住。`fsync_ctrl`
现按 AXI 规则分别锁存地址和数据，两路都到齐才改 `ctrl_en` 并回 `BVALID`。
`tb_fsync_ctrl` 已覆盖先地址后数据的 `fsync_stop` 和先数据后地址的
`fsync_start`。2026-11-18 的 BOOT 已带上这个写通道，板上 `fsync_start` /
`fsync_stop` 可以应答。读 `0x80040004` 是单通道，心跳本身不写寄存器。

### 10.7 与域控 gPTP 对齐

2026-11-25 已在板上按上升沿联合发布，不再使用 ILA 单次测相，也不把雷达
推到 100 ms 整点。域控 gPTP 是主钟。本机 `ptp4l` 在 `enp3s0f0` 上做从钟，
只锁 `/dev/ptp1`，不改 Linux 系统时间。主机每秒至少写一次 `/dev/ptp1`。
两笔 BAR 写把卡上的本地计数换成 gPTP。C2H 每个上升沿回一条 16 字节记录，
用序号识别，周期取 `(t_b-t_a)/(seq_b-seq_a)`。

视频和雷达共用算出的 `edge0`。三路各有一帧完整写入 DDR，且下一个沿还剩
至少 5 ms 时，才把 PCIe 许可位置 1。许可位与 PS 开关相与。D10 已经为高时
打开许可，不发明一个沿。进行中的帧走到帧尾。雷达只做一次对齐：前雷达槽
31，发送时刻是 `edge0` 加上该包相对前雷达帧的有符号差，再加上相机延迟、
雷达延迟和 trim。已发出的包和已经在 DDR 里的帧不再搬动。

相位文件合同里的写卡提前量仍是 20 ms。实播的视频写入改到上一沿之后 2 ms
开始，给三路 H2C 留出写完时间，避免写进正在扫描的槽。`physical_sync` 和
`hardware_fsync` 仍是 `NOT_RUN`。

2026-11-25 22:08、22:09、22:11、22:13 四轮都是 `ptp_schedule: true`，日志为
`permit 0`、`edge0`、`permit 1`，`stop_reason=completed`，`ok: true`。
22:06 那轮许可已经打开，随后一路雷达迟到 100019 µs，超过 100 ms 门限停掉。

## 11. EBD与帧计数

### 11.1 参考来源

EBD模板来自997 HIL台架中成功运行的Sensor8接收缓冲，不是凭寄存器注释
人工构造。

### 11.2 ROM结构

```text
6行 × 960个64 bit word/行
总计5760个64 bit word
```

Vivado预综合门禁要求该ROM推断为Block RAM，避免大量LUT消耗。

### 11.3 动态帧号

OX08D EBD中寄存器`0x462A..0x462D`表示32 bit frame counter。模板中的静态
frameCnt会导致NvSIPL持续报告frame discontinuity。

`mipi_gen_uyvy`保留997模板，只在每帧发送时动态替换这四个字节：

```text
0x462A ← frame[31:24]
0x462B ← frame[23:16]
0x462C ← frame[15:8]
0x462D ← frame[7:0]
```

修复后域控不再持续报告
`NOTIF_WARN_ICP_FRAME_DISCONTINUITY`。

当前回归入口是`tb_mipi_gen_uyvy_reserved_rom.v`。仓库中的
`tb_mipi_gen_uyvy_ebd_rom.v`属于早期168 bit RAW/EBD实验，参数接口已经与
现行96 bit `mipi_gen_uyvy`不一致，不得把它作为当前UYVY合同。

## 12. Block Design与PS裸机程序

### 12.1 独立UYVY设计

UYVY使用独立`design_uyvy`，不覆盖RAW12的`design_1`：

```text
Top                design_uyvy_wrapper
BD                 design_uyvy
Lane module        lane_inject_uyvy
Generator          mipi_gen_uyvy
CSI datatype       YUV422_8b
CSI MAX_BPC        8
CSI pixel mode     4
CSI AXIS width     96
subset S/M bytes   12/12
```

`build_uyvy.tcl`在综合前逐项校验顶层、三路module reference、ATG镜像、
CSI参数、TUSER remap以及XDMA设备号、Gen3 x4和250 MHz配置，防止高成本
综合使用错误顶层。

### 12.2 PS格式选择

编译PS程序时定义`VIDEO_FORMAT_UYVY`：

```text
VIDEO_FRAME_BYTES 16588800
VIDEO_HSIZE       7680
VIDEO_VSIZE       2160
VIDEO_LINE_BEATS  480
VIDEO_CSI_DATATYPE 0x1E
VIDEO_SLOTS       3
```

必须带 `-DVIDEO_FORMAT_UYVY` 编译。未定义时 `video_format.h` 使用 RAW12
行宽：HSIZE/STRIDE 为 5760，帧长 12,441,600。光栅每行仍消耗 7680 字节，
5760×2160 只够 1620 行图像。加上顶部 2 行 EBD 后，发送停在 `line_count=1623`
的第一个像素，`pix_ready=1` 且 `pix_valid=0`。此时 `frame_ok` 仍为 1，
D10 脉冲仍在，但槽不会释放。主机每路写完 3 帧后 `write()` 阻塞，看起来像
短写。UYVY 的 ELF 必须是 `mov w0, #0x1e00`（7680），VSIZE 仍为 2160。

### 12.3 MAX96717 datatype映射

`vitis/iic_test/src/maxchip.c`使用`VIDEO_CSI_DATATYPE`配置映射寄存器。
UYVY构建写入`0x1E`，确保串行器按YUV422 8 bit转发。

## 13. 仿真、综合与BOOT

### 13.1 RTL仿真

```bash
cd /data/work/gmsl_4ev/code/mipi_gmsl/zu4_pcie_gmsl_tx1rx1_6gloop
./run_uyvy_xsim.sh
```

必须通过：

```text
PASS tb_uyvy_gearbox
PASS tb_lane_uyvy
PASS tb_mipi_gen_uyvy
PASS tb_mipi_gen_uyvy_reserved_rom
PASS tb_mipi_line_gap_diag
PASS tb_fsync_ctrl
```

`tb_fsync_ctrl` 同时检查复位默认接通、分拍写、开关前后的沿计数，以及
高电平期间打开开关不会造出上升沿。

### 13.2 EBD BRAM门禁

```bash
vivado -mode batch -source preflight_mipi_gen_ebd.tcl
```

若没有推断出Block RAM，门禁直接失败。

### 13.3 创建BD与实现

```bash
vivado -mode batch -source create_uyvy_bd.tcl
vivado -mode batch -source build_uyvy.tcl
```

`build_uyvy.tcl`限制并行job为2，避免32 GiB主机在多个OOC综合并发时
swap/OOM；同时复用已在硬件验证的增量checkpoint，并逐项检查PCIe primitive
位置。

### 13.4 BOOT组成

UYVY BOOT由以下三部分组成：

```text
FSBL       fsbl_a53.elf
PL         design_uyvy_wrapper.bit
A53        iic_test_uyvy.elf
```

当前串口开关这一版的 BIF：

```text
vitis/iic_test_system/_ide/bootimage/iic_test_system_uyvy_fsync_uart.bif
```

它指向 FSBL、`project_1.runs/impl_uyvy/design_uyvy_wrapper.bit`，以及带
`-DVIDEO_FORMAT_UYVY` 的 `vitis/iic_test/uyvy_build/iic_test_uyvy.elf`。
分拍写修正进比特流之后要重新 `bootgen`，再替换 SD 上的 `BOOT.bin`。只换
ELF 修不好 `fsync_start` / `fsync_stop` 卡顿。

BIF是可审计的组成配方；bitstream、ELF和BOOT.bin属于本机构建产物，可能
未纳入Git。写SD前必须对目标文件重新执行`sha256sum`，并记录实际烧写文件，
不能只依赖旧文档中的历史哈希。

2026-11-25 槽锁这一版的 BIF 是
`vitis/iic_test_system/_ide/bootimage/iic_test_system_uyvy_frame_slot.bif`。
FSBL 与 `iic_test_uyvy.elf` 未换，ELF sha256 为
`54000a9ff83ef2abd396f5fbb1a5ebc267d7135c98070a1ff5cbc7785fd2d066`。
比特流是 `project_1.runs/impl_uyvy/design_uyvy_wrapper.bit`，6,572,453
字节，sha256 为
`eb78e9632cdd2e3142f705cd47e7c836c4bfaaff37b06bb9e58f5decb19da06c`。
签核：WNS +0.161 ns，TNS 0，WHS −0.020 ns，THS −0.020 ns，1 个保持时间
终点。该路径是 150 MHz 的 `edge_counter_reg[47]` 到 100 MHz 的
`s_axi_rdata_reg[15]`。PCIe 通道和时钟缓冲位置与既有约束一致。

SD 上的 `BOOT.bin` 为 6,747,016 字节，sha256 为
`1dea9bff9aee2a4f978f0e6ecb5dabc3990cf269291f542aacbd7a7921a947c4`。
替换前的镜像备份为 `BOOT.bin.20261125_2150_pre_frame_slot`，sha256 为
`dd9d02dba4d49a906290ce069ae5624ce8372028d0d157b5b6f747667b33a3e9`。
注入卡于 2026-11-25 21:53 重新枚举。主机没有重启。

## 14. JTAG与ILA验证

### 14.1 JTAG目标

JTAG验证用于在不依赖SD启动的情况下确认：

- 正确的UYVY bitstream已经下载；
- A53使用UYVY VDMA参数；
- PCIe配置没有因EBD或CSI修改而回归；
- 三路PG260入口有连续握手；
- `DT=0x1E`、`WC=7680`；
- 三路均有frame_start/frame_done；
- 行内没有非法`tvalid`空洞。

### 14.2 关键ILA判据

```text
TVALID = 1 且 TREADY = 1
TLAST每行出现一次
DT = 0x1E
WC = 7680
tx1/tx2/tx4 frame计数持续增加
line_gap = 0
```

ILA只能证明PG260入口合同和板内数据推进，不能单独证明GMSL和ThorA已经
收到图像。最终结论必须结合MAX96717和NvSIPL。

## 15. 启动与发送

### 15.1 SD启动

1. 将已确认的UYVY `BOOT.bin`写入SD卡BOOT分区；
2. 插回注入卡并重新上电；
3. 等待PL配置和A53初始化；
4. 在服务器恢复PCIe；
5. 启动三路发送。

### 15.2 PCIe恢复

```bash
cd ~/zhang
sudo ./recover_pcie_inject.sh
```

成功输出必须包含：

```text
Endpoint: 0000:04:00.0 (10ee:9034)
Kernel driver in use: xdma
Link: 8.0 GT/s PCIe, x4
```

### 15.3 三路发送

```bash
cd /data/work/gmsl_4ev/code/mipi_gmsl/zu4_pcie_gmsl_tx1rx1_6gloop
./host/pcie_uyvy \
  host/frames_uyvy/tx1_forward_far.uyvy \
  host/frames_uyvy/tx2_forward_wide.uyvy \
  host/frames_uyvy/tx4_backward.uyvy
```

发送器运行时禁止复位、热插拔或执行PCIe恢复脚本。

## 16. ThorA NvSIPL验收

### 16.1 进入注入环境

```bash
cd ~/zhang
./enter_thorA_through_TBOX.sh
```

ThorA中执行：

```bash
/root/pcie_inject_nvsipl_env.sh start
```

该脚本切换HIL Query和DevBlk环境。测试结束必须执行`recover`恢复生产环境。

### 16.2 Sensor8单路

```bash
nvsipl_camera \
  -c X3C_OX08D10_031_16v_hil \
  -m "0x0000 0x0000 0x0001 0x0000" \
  -R -0 -1 -2 -s -r 600 -v 4 \
  2>&1 | tee /root/nvsipl_sensor8_manual.log
```

### 16.3 三路联合

```bash
nvsipl_camera \
  -c X3C_OX08D10_031_16v_hil \
  -m "0x0000 0x0000 0x1101 0x0000" \
  -R -0 -1 -2 -s -r 1800 -v 4 \
  2>&1 | tee /root/nvsipl_sensor8_10_11_manual.log
```

### 16.4 验收判据

- Sensor8、Sensor10、Sensor11持续接近30 fps；
- `ICP_CAPTURE_TIMEOUT=0`；
- `BAD_INPUT=0`；
- CRC错误为0；
- frame discontinuity为0；
- 服务器三路frame计数持续增加；
- PCIe测试期间保持Gen3 x4。

HIL应用可能打印`Queue timeout`。只有在Sensor输出停止或伴随ICP错误时，
它才是链路失败证据，不能脱离帧率和错误计数单独判断。

### 16.5 MAX96717辅助证据

```bash
/root/read_ser_0x42 /dev/i2c-9
```

关键状态：

```text
0x0112 = 0x8A  检测到有效CSI像素时钟和长包
0x0112 = 0x0A  没有检测到有效输入
```

## 17. 独立三路实时预览

### 17.1 为什么不直接用camera_service

当前HIL模式下生产`camera_service`的NvSciStream同步协商没有完成验收，
而完整链路判断首先需要证明ICP帧能够被应用消费。因此新增独立程序直接使用
NvSIPL completion queue，不修改、不替换生产`camera_service`。

### 17.2 数据流

```text
NvSIPL ICP
  → CUDA提取3840×2166 packed UYVY
  → 裁掉顶部2行和底部4行
  → UYVY转BGR
  → 缩放到960×540
  → JPEG
  → 三路MJPEG
```

### 17.3 启停

```bash
/root/img_transfer_v2/main.sh start
/root/img_transfer_v2/main.sh status
/root/img_transfer_v2/main.sh stop
```

网页：

```text
http://172.31.17.9:8089/
```

### 17.4 为什么网页只有约10 fps

启动脚本设置`CS_HIL_PREVIEW_FPS=10`，主动降低三路4K颜色转换、缩放和JPEG
编码负载。底层注入和ICP仍为30 Hz。其余帧只是不进入网页预览，不是PCIe或
GMSL丢帧。

### 17.5 偏色修复

旧实现先缩放交错UYVY，再转BGR。横向插值把交替存放的U/V混合，使红色货车
变成紫色。

抓取ICP原始帧后：

- 直接按UYVY解码颜色正常；
- U/V互换后颜色明显错误；
- 因此FPGA和NvSIPL字节顺序正确。

修复顺序：

```text
UYVY → BGR → 缩放 → JPEG
```

颜色回归测试使用饱和红色UYVY块，防止再次引入相同问题。

## 18. 故障定位

### 18.1 `lspci`看不到Endpoint

优先检查：

1. SD中是否为UYVY成功镜像；
2. PL DONE；
3. 注入卡PS/PL是否真正复位；
4. Root Port是否完成Gen3 retrain；
5. 再执行`recover_pcie_inject.sh`。

单纯重复`insmod`不能让不存在的Endpoint出现。

### 18.2 只有2.5 GT/s

这是Gen1降级。恢复脚本会在SBR前后设置Target Link Speed=Gen3并触发
directed retrain。链路未恢复到8.0 GT/s时不要开始三路发送。

### 18.3 MAX96717 `0x0112=0x0A`

说明串行器没有检测到合法CSI输入。依次检查：

- 上位机是否已经完成文件加载并开始计数；
- XDMA是否绑定到当前Endpoint；
- VDMA是否halt或有错误位；
- ILA是否有TVALID/TREADY；
- DT、WC、lane数和DPHY时钟配置是否一致。

### 18.4 NvSIPL status 10

status 10发生在初始化阶段，通常不是“没有图像内容”，而是设备块、串行器地址、
链路锁定或Query/DevBlk环境不满足。先确认使用注入环境和正确mask，再检查
MAX96717地址及锁定状态。

### 18.5 FPS为0或ICP timeout

按边界逐层检查：

```text
pcie_uyvy计数
  → PCIe Gen3 x4和XDMA
  → VDMA状态
  → ILA PG260入口
  → MAX96717 0x0112
  → NvSIPL Sensor FPS
```

不要仅凭`camera_service`日志判断底层CSI链路。

### 18.7 每路只收下 3 帧然后短写

三路各完成 3 次 16,588,800 字节写入后，H2C 停在 BUSY 且
`completed_desc_count=0`，引擎 ID 仍可读。先看串口。持续打印
`everything is ok` 说明 D10 方波在开关之前仍然存在，开关默认也是接通的。

接着核对 A53 是否按 7680 编程 VDMA。5760 行宽会把光栅停在第 1623 行，
槽不释放，表现就是每路 3 帧后堵住。ILA 上若 D10 脉冲和三路 `frame_ok`
都为 1，同时 `pix_valid=0`、`pix_ready=1`，原因在 VDMA 行宽，不在开关。

引擎 ID 变成 `0xffffffff` 是另一件事：上电后 DMA 引擎未恢复，先做 PCIe
恢复，再查行宽。

### 18.8 `fsync_start` 后串口停住

心跳停在某一行 `everything is ok`，没有 `fsync started` 或
`fsync stopped`。`Xil_Out32` 写 `0x80040000` 时地址和数据被拆成两拍，
旧从机等不到同一拍的 `AW+W`，`BVALID` 不回来，后面的 `xil_printf` 也不会
执行。读计数的心跳不触发这个问题，所以卡住前心跳可以一直正常。

修复在 `fsync_ctrl.v` 的写通道，必须换包含该修正的比特流并重新上电。
软件侧命令字符串不用改。在新 BOOT 启动之前不要发这两条命令。

### 18.6 网页有旧图但FPS为0

网页保留最后一张JPEG。若`fps_fresh=false`或FPS为0，说明没有新帧，缓存图
不能证明链路仍在传输。

## 19. 验收证据分层

### 19.1 上位机

- 三路输入长度均为整帧倍数；
- lane计数持续增加；
- 固定比例加载为`N/3N/N`；
- 约39分钟运行中三路计数一致。
- `test_mcap_to_uyvy`、格式、节拍、重复和同步加载测试通过。

### 19.2 PCIe与板内

- Endpoint `10ee:9034`；
- XDMA、8.0 GT/s、x4；
- 三个H2C节点；
- VDMA无错误；
- ILA `DT=0x1E`、`WC=7680`、无line gap。
- PCIe恢复脚本隔离测试16项通过、0项失败。

### 19.3 GMSL与NvSIPL

- MAX96717 `0x0112=0x8A`；
- Sensor8单路10分钟约30 fps；
- Sensor8/10/11三路30分钟约30 fps；
- ICP timeout、BAD_INPUT、CRC、frame discontinuity均为0。

### 19.4 应用预览

- 三路JPEG内容和时间戳持续变化；
- 三路约9.98 fps；
- 停发后5秒内归零；
- 恢复发送后自动恢复；
- UYVY颜色与服务器源帧一致。
- `img_transfer_v2`网页、FPS和2166行裁剪测试13项通过。

只有四层证据同时满足，才能宣称当前三路全链路验证通过。

## 20. 七路扩展与内存边界

### 20.1 为什么32 GB不够全量预加载

```text
单帧4K UYVY       16,588,800 bytes
40秒×10 Hz×1路    约6.64 GB
40秒×30 Hz×1路    约19.91 GB
七路全30 Hz       约139 GB
```

限制来自“把解码后的无压缩UYVY全部装入内存”，不是MCAP、PCIe或UYVY格式
本身不能支持七路。

### 20.2 七路正确方向

```text
MCAP/H.265顺序读取
  → NVDEC或软件流式解码
  → 每路有限深度环形缓冲
  → 统一时间轴调度
  → XDMA发送
```

内存只与环形缓冲深度相关，不再随素材时长增长。

### 20.3 七路实施前必须重新评估

- 七路H.265实时解码吞吐；
- NVMe/文件系统带宽；
- 七路4K UYVY总PCIe载荷；
- XDMA H2C通道数量；
- Zynq DDR读写带宽；
- HP端口、VDMA、BRAM和LUT资源；
- 七路CSI/GMSL物理通道；
- 统一时间戳和硬件FSYNC。

这些是未来方案边界，不能写成当前三路版本已经具备的能力。

## 21. 关键文件索引

### Host

```text
host/mcap_convert.py
host/mcap_to_uyvy.py
host/mcap_formats.py
host/frame_format.h
host/pcie_uyvy.cpp
host/triple_sender.h
host/frame_pacer.h
host/frame_repeater.h
host/synchronized_load_plan.h
host/test_mcap_to_uyvy.py
host/test_frame_format.cpp
host/test_synchronized_load_plan.cpp
```

### PL / Vivado

```text
create_uyvy_bd.tcl
build_uyvy.tcl
run_uyvy_xsim.sh
preflight_mipi_gen_ebd.tcl
project_1.srcs/sources_1/new/lane_inject_uyvy.v
project_1.srcs/sources_1/new/uyvy_gearbox.v
project_1.srcs/sources_1/new/mipi_gen_uyvy.v
project_1.srcs/sources_1/new/fsync_ctrl.v
project_1.srcs/sources_1/new/frame_slot.v
project_1.srcs/sources_1/new/fsync_permit.v
project_1.srcs/sim_1/new/tb_fsync_ctrl.v
project_1.srcs/sources_1/new/997_uyvy_reserved_64.mem
project_1.srcs/sim_1/new/997_EBD_REFERENCE.md
```

### PS / Vitis

```text
vitis/iic_test/src/video_format.h
vitis/iic_test/src/display_demo.c
vitis/iic_test/src/maxchip.c
vitis/iic_test/uyvy_build/iic_test_uyvy.elf
vitis/iic_test_system/_ide/bootimage/iic_test_system_uyvy_fsync_uart.bif
vitis/iic_test_system/_ide/bootimage/iic_test_system_uyvy_frame_slot.bif
```

### ThorA独立预览

```text
/home/ubuntu/zhang/hos_dev/multicast_2/hil_preview_direct.cpp
/home/ubuntu/zhang/hos_dev/multicast_2/CHilPreviewWriter.cpp
/home/ubuntu/zhang/img_transfer_v2/
ThorA: /root/img_transfer_v2/
```

## 22. 最终结论

当前版本已经用代码、仿真、实现、JTAG/ILA、MAX96717寄存器和ThorA NvSIPL
共同证明三路UYVY链路：

```text
服务器
  → PCIe Gen3 x4
  → 注入卡DDR
  → CSI-2 YUV422 8 bit
  → GMSL2
  → ThorA NvSIPL ICP
```

三路可持续约30 fps，EBD帧号连续，独立应用能够消费并发布动态画面。
DDR→MIPI 已由 D10 上升沿放行：空闲且槽为 `FULL` 时这一拍发送；没有完整帧
就丢掉这一拍，不重复上一帧。串口 `fsync_start` / `fsync_stop` 的分拍写已在
2026-11-18 的比特流里。2026-11-25 的镜像再加上 C2H 授时、PCIe 许可位和
三槽读写锁。同一时刻一路画面的上下帧交错，在这次冷启动后的播放里肉眼已
看不到。

剩余工作是生产 `camera_service` 的 H265 发布，以及七路流式架构。
`physical_sync`、`hardware_fsync` 和 2026-11-25 这轮的 `thor_nvsipl`
仍是 `NOT_RUN`。签核还剩一条 −0.020 ns 的保持时间。
