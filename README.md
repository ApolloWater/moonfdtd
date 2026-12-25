# moonfdtd

二维电磁场时域有限差分库，面向相控阵、介质光学和波导的教学与数值实验。网格、材料更新、激励、端口和远场运算用 MoonBit 实现，只使用官方标准库。Native、Wasm-GC 和 JS 使用同一份求解器。

[打开工作台](https://apollowater.github.io/moonfdtd/) · [公共接口](pkg.generated.mbti) · [基准方法与数据](https://github.com/ApolloWater/moonfdtd/blob/main/docs/BENCHMARK.md)

0.3.0 提供四个实验。相控阵同屏对比理想阵列因子、空场全波参考与实时全波闭面 NTFF（含自动稳态与有效性状态），并提供基于离散 Maxwell 互易的 13 阵元伴随相位优化器；金属波导使用双平面模态投影与导纳功率归一化给出 S 参数及 M2 模式转换；光学实验可切换双凸透镜、双缝以及任意角度色散匹配 TFSF 散射（`Scatter TMz / Scatter TEz`，同屏叠加解析 2D Mie 双站 RCS 与实时散射场 NTFF）；沙盒可选择 TMz 或 TEz 的点源和线源。选择 Metal 或 Dielectric 在场图上拖动可直接修改材料，Erase 恢复真空，Undo / Ctrl+Z 撤销最近 20 笔涂画，Save / Load 支持 `moonfdtd-exp-v1` JSON 实验快照导出与校验导入。选择 Probe 并拖动准星，右侧示波器从新位置重新采集。

## 安装和运行

本地实测使用 moonc 1.0.0-rc2+ca74ebe6d、Python 3.10 和 Node.js 24。该工具链使用 moon.mod。模块没有注册表依赖，构建时未产生锁文件。

在仓库根目录运行平面波示例，无需安装额外库。

```sh
moon run examples/pulse --target native --frozen --deny-warn
```

它在 96 × 64 的真空网格中注入高斯脉冲，输出总场区和散射区的峰值，分别约为 0.996 和 6 × 10⁻¹⁶。示例源码位于 examples/pulse/main.mbt。

以下命令安装 Mooncakes 已发布的版本。使用 0.3.0 新接口前请核对版本，尚未发布时可在本仓库直接运行。

```sh
moon add ApolloWater/moonfdtd
```

可执行包的 moon.pkg 配置如下。

```moonbit
import {
  "ApolloWater/moonfdtd" @fd,
}
pkgtype(kind: "executable")
```

将下面的代码放入该包的 main.mbt。它记录穿过介质单元的脉冲，并读取两个探针的复频谱幅度。

```moonbit
fn main {
  let g = try! @fd.Grid::new(96, 64, 0.6, 12)
  try! g.medium(48, 32, 2.25)
  let p = try! @fd.Ports::new(g, [(34, 32), (62, 32)], 0.18)
  try! g.add(25, 32, 1.0)
  for _ in 0..<260 {
    g.step()
    p.record()
  }
  for i in 0..<2 {
    let v = try! p.read(i)
    println(v.magnitude())
  }
}
```

固定参数的示例用 try! 简化错误处理。来自用户的输入应捕获 Invalid。完整签名见 [公共接口](pkg.generated.mbti)。

## 计算约定

- 正方形网格，格距、真空光速和真空波阻抗均归一为 1。若物理格距为 Δ，时间单位为 Δ/c，角频率单位为 c/Δ。方向角在核心接口使用弧度。网格 y 轴正向由调用者约定。
- Grid 以一维连续数组分别存放各分量。TMz 更新 Ez、Hy、−Hx，TEz 更新 Hz、−Ey、Ex，沿边分量与中心标量相差半个空间步和半个时间步。TEz 在边上取相邻介电常数的算术平均。默认使用 TMz，指定 mode=@fd.TEz 可切换极化。
- Grid::new 要求每边至少 5 格，总格数至多 800 万，0 < Δt ≤ 1/√2。每个吸收方向须留出至少 5 格内部区域。CPML 用三次电导率剖面、复频移和四个递归记忆场，κ = 1。厚度为 0 时最外层标量固定为零。periodic_y=true 接通上下边并仅在 x 方向吸收。
- medium 设置相对介电常数或 PEC。要求 1 ≤ εr ≤ 10⁸，μr 固定为 1。先布置全部背景介质，再对同一单元重复调用 disperse 叠加振子。各极点满足 P″ + γP′ + ω₀²P = ωp²E，ω₀ = 0 对应 Drude，正值对应 Lorentz。TMz 极化位于中心，TEz 各单元对相邻电场边各贡献一半极化率。所有振子读取同一时间层的电场。
- 要求 ωp > 0、0 ≤ γΔt < 2。保守门限为 Δt²(8 + max ω₀² + max_cell Σωp²) < 4。带极点单元及 TEz 共享边的邻居禁止热改材质。设置 PEC 时清除中心场值及 TEz 相关电场边。运行中改变介质可能引入瞬态或做功，守恒测试只在静态材料上进行。
- Plane 用一维辅助 Yee 线向 +x 法向注入，沿闭合矩形四边修正差分项。每步调用一次 Plane::step，已包含网格推进。轮廓两侧应留真空，散射体应置于内部。辅助线末端采用一阶 Mur 条件。
- Ports 在每次 record 时按 exp(−iωt) 累加同一组点探针，多个频点分别建组。以同源同窗空场作参照，scatter 返回复数 S11 = 入口总场 / 入口空场 − 1 和 S21 = 出口总场 / 出口空场。输出端口默认编号 1，可另选。该定义去除了空场传播相位，适用于匹配的单模测量。近零参考会报错，仍需避开激励带宽之外的弱信号。
- Contour 采集闭合面内外相邻标量的 DFT。far 用离散格林恒等式对每条跨界边的场值与平面波测试函数做反对称求和，得到省略公共径向因子的复远场。轮廓应包围全部辐射源且与吸收层分离，轮廓及外部传播区应为均匀真空。比较方向图时按峰值归一化。

## 几何与诊断

paint 以整数格光栅化，超出可写网格的部分裁掉。Box 从角点开始，Disk 和 Lens 使用中心，Lens 的参数为半孔径、单侧矢高和是否平凸。Rails 从角点给出长度、内部空隙、壁厚和纵向开关。Slits 使用屏幕起始列和中线行，参数为半高、厚度、半间距和开口半宽。Lattice 从第一个孔中心给出列数、行数、周期和半径，可在高折射率基底上写入真空孔。brush 支持圆形和方形笔刷，interior=true 保护吸收区。

在前面的示例中，可在施加激励之前插入以下操作。

```moonbit
  try! g.paint(44, 32, @fd.Lens(15, 4, false), 2.25)
  try! g.brush(55, 24, 2, 1.0, pec=true, interior=true)
  try! g.disperse(44, 32, 0.055, 0.0, 0.04)
  try! g.disperse(44, 32, 0.105, 0.24, 0.048)
```

advance 批量推进无外部驱动的时间步。snapshot、average、energy_frame 接收长度为 nx × ny 的可复用 FixedArray[Double]，索引为 y × nx + x。average 的权重取 1/k 可得到前 k 次采样的均值，固定权重则得到指数加权平均。probe 返回中心标量、电场平方、瞬时电磁能量密度与两个方向的坡印廷分量。诊断将两侧边分量空间平均到中心，时间仍相差半步。能量采用 ½(ε∞|E|² + |H|²)，不包括色散振子的储能或损耗。

## 复现与实测

在仓库根目录执行以下命令。Python 脚本只使用标准库，直接运行三个后端并解析观测值，无预存参考数据。

```sh
for t in native wasm-gc js; do
  moon check --target "$t" --frozen --deny-warn
  moon build --release --target "$t" --frozen --deny-warn
  moon test --target "$t" --frozen --deny-warn
  moon run examples/pulse --target "$t" --frozen --deny-warn
done
python3 verification/check.py
python3 verification/ntff_check.py
python3 verification/adjoint_check.py
python3 verification/guide_check.py
python3 web/build.py
node verification/engines.mjs
moon package --frozen --list
```

| 后端 | 严格检查与构建 | 测试 | 脉冲示例 |
| --- | --- | --- | --- |
| Native | 通过 | 22/22 | 通过 |
| Wasm-GC | 通过 | 22/22 | 通过 |
| JS | 通过 | 22/22 | 通过 |

下表为本次复算的最大误差，取三个后端的最差结果。各项阈值在 verification/check.py 中固定，超限时进程失败。

| 指标 | 实测 | 验收上限 |
| --- | ---: | ---: |
| S11 幅度绝对误差 | 3.313955450e-03 | 0.006 |
| S21 幅度绝对误差 | 1.110343358e-03 | 0.002 |
| 反射与透射功率之和偏离 1 | 6.999319557e-05 | 0.0005 |
| 截止频率相对误差 | 8.726258658e-04 | 0.003 |
| 相速度相对误差 | 7.083633778e-04 | 0.003 |
| 群速度相对误差 | 6.096732886e-03 | 0.008 |
| NTFF 归一化幅度绝对误差 | 1.927277740e-03 | 0.012 |
| CPML 晚到回波峰值比 | 6.438141730e-05 | 0.001 |
| TMz 双极点复介电常数绝对误差 | 1.077535111e-03 | 0.002 |
| TEz 双极点复介电常数绝对误差 | 1.077535396e-03 | 0.002 |
| 三端两两最大绝对差 | 5.928590951e-14 | 1e-9 |
| 三端两两最大相对差 | 4.885815208e-13 | 1e-7 |

- 平板采用空气、折射率 1.5 的 20 格介质和空气，横向周期边界。五个角频率从 0.075 到 0.135。独立基准将两个菲涅尔界面间的多次反射按等比级数求和，与有无介质两次脉冲计算的幅度比对。
- 波导采用矩形金属波导单横向正弦模的二维截面，壁间距 32 格。对三个连续波频点取相隔 14 格的相位差，计算传播常数 β。中心频点反推截止角频率 √(ω²−β²)，与 π/32 比较。相速度取 ω/β，群速度取两侧频点的 Δω/Δβ，与连续色散关系对照。
- 阵列由五个相距 12 格、逐元延时 6 的线源构成。在 ω = 0.18 下，每隔 5° 取一次 NTFF，与按几何路程和激励延时计算的阵列因子比较，共 72 个角度。
- 双极点色散实验在均匀介质内部由三点相量反推复介电常数，与 Drude 和 Lorentz 两个振子的连续解析和比较。改变第二个振子的强度后，两种极化的偏差均升至约 0.2531。
- 三端逐行比对所有数值，包含负向算例。相对差分母取两值绝对值和 10⁻¹² 中的最大者。关闭 24 格 CPML 后，回波峰值比升至 1.0436744。将平板折射率改成 1.7 后，S11 幅度最大偏差升至 0.2317974。两次都触发原阈值。Δt = 0.72 由 Courant 检查拒绝。

## 步进吞吐量

在含 33232d1 的完整检出中执行 `python3 verification/speed.py`。在 Ryzen 9 8945HX 上，同一 256 × 192 TMz 算例推进 1200 步。两个版本交替运行，舍弃首轮后取三轮耗时中位数。计入进程启动和初始化，排除编译与绘图。实测数值会随硬件和负载变化。

| 目标 | 0.1.0 Mcells/s | 0.2.0 Mcells/s | 倍率 |
| --- | ---: | ---: | ---: |
| Native | 85.53 | 172.92 | 2.02× |
| Wasm-GC | 116.54 | 188.75 | 1.62× |
| JS | 77.89 | 113.97 | 1.46× |

## 浏览器和发布

web/build.py 从 web/engine 构建两种产物。0.1.0 的 engine.wasm 为 13917 字节，gzip 后为 6032 字节。0.2.0 基线 release 文件为 22016 字节（gzip 级别 9 为 9524 字节）。0.3.0 正式版在本地 moonc 1.0.0-rc2 下为 45539 字节（gzip 级别 9 为 19088 字节），在 GitHub Actions moonc 1.0.0-rc3 下为 45506 字节（gzip 级别 9 为 19052 字节）。当前本地开发版新增任意角度色散匹配 TFSF（`Plane::oblique`）与实时 `Scatter TMz / TEz` 双站 RCS 对比后，在本地 moonc 1.0.0-rc2 下为 **54008 字节**（gzip 级别 9 为 **22266 字节**）。体积仅指模块，不含界面或回退代码。

- dist/site/ 为静态站点目录。执行 `python3 -m http.server 8000 --directory dist/site` 可在本机预览。
- dist/moonfdtd.html 内联样式、脚本、Wasm-GC 和 JS，双击即可离线运行。模块实例化失败时自动加载 JS。
- 工作台中的瞬时波场来自 FDTD，暖色表示正值，冷色表示负值，色标按场景截幅。强度图为每步权重 0.025 的电场平方指数加权平均。光学与沙盒剖面取 x = 266 的归一化强度。
- 相控阵极图同屏对比四条曲线（共享 −180° 至 180°、1° 步进及统一 dB 标尺）：虚线理想阵列因子（Ideal AF / Ideal scan，仅用于选相位）、实线空场全波参考（Empty ref，冻结于匹配相位/间距/波长下的无障碍稳态峰值）和实线实时全波闭面 NTFF（Full-wave，复用 @fd.Contour，框选 x = 24…311、y = 19…221）。所有曲线均相对于空场参考峰值归一化（不各自归到 0 dB）。显示坐标 y 向下、图上正角向上，调用 Contour::far(-(deg * RAD)) 统一符号。
- 调相、改变间距/波长或涂画材质会立即清除旧的全波窗口并重新等待瞬态衰减与相邻窗口收敛（默认等待 480 步，整周期窗口 ≥ 80 步，复相量 L2 漂移 ≤ 1.5% 且外向能流漂移 ≤ 2.5%）。材质越过内留真空保护带、遮挡阵元、信号过弱或超过最大窗口仍未收敛时，界面明确阻断定量比较并隐藏失效曲线。Ideal scan 仅优化理想阵列因子；Optimize full-wave 利用离散 Maxwell 洛伦兹互易原理，在单次伴随 FDTD 求解中反演 13 阵元对当前障碍物（PEC 与任意介质）的复耦合，直接给出全局最优单位幅度相位并同屏叠加珊瑚色虚线优化前曲线（Before opt）与目标角跃升连线。
- 相控阵 Curve CSV 现为 362 行（含表头，−180° 至 180°），保留角度与理想曲线并新增 ref_ntff_dB、live_ntff_dB、ref_ntff_raw、live_ntff_raw、ref_peak_raw、ntff_status、ntff_valid、ref_ready、has_obstacle、phase_deg、scan_phase_deg、pitch_cells、wavelength_cells、target_deg、live_step、ref_step、window_steps、phasor_drift、flux_drift、before_opt_dB、before_opt_raw、opt_active、before_ready、opt_pred_gain_dB、opt_target_deg 以及全部 13 个阵元相位 phi0_deg…phi12_deg。未就绪或失效时对应 dB 与 raw 字段留空。相比 0.2.0 的 722 行（0.5° 仅理想阵列因子），字段已明确区分理论值与实测值并支持独立复算。
- 波导宽度为 28 格，六个归一化频率为 m/360（m = 8…13）。已升级为离散 Yee 横截面正弦基模态投影（Mode 1 与 Mode 2）、双平面前后行波分离与离散模态导纳功率归一化 S 参数（不再需要第二条直波导网格）。m = 13（f = 0.03611）高于第二横模截止 f_c2 = 0.03567，界面用虚线标记 2-mode 并以薄荷绿谱柱显示 M2 模式转换，实时给出 Σ|S|² 功率守恒区间与自动收敛状态（Settling / Sampling / Converged / Port invalid）。画笔破坏端口或壁面时立即阻断比较。波导 Curve CSV 为 7 行（含功率和、传播模数、M2 幅度与有效性）。
- Space 暂停或继续，Step 单步，Reset 恢复当前场景，Undo / Ctrl+Z 撤销上一笔涂画（最多 20 步）。顶部 Save / Load 支持 `moonfdtd-exp-v1` JSON 实验快照导出与严格校验导入（含场景、参数、探针、笔刷序列与 13 阵元优化相位）。修改透镜折射率、切换实验或激励类型会重置，画笔和调相保留当前场。Export PNG 保存带标尺的场图，Curve CSV 保存当前响应，Probe CSV 导出至多 384 个时间样本。
- GitHub 仓库需在 Pages 设置中选择 GitHub Actions。推送 main 后，pages.yml 从源码构建站点并上传离线文件，ci.yml 独立执行三端测试和解析复算。

## 适用范围

二维、线性、各向同性、均匀正方形网格。有限采样会带来数值色散、曲面阶梯误差、频谱泄漏和吸收边界残余反射。建议从介质内最短波长至少 15 至 20 格起步，逐次细化网格、加厚吸收层并延长记录，检查结果是否收敛。演示滑块允许粗网格以观察这些影响。上表仅适用于所列离散参数。多模端口需额外做模态投影和功率归一化。核心库现已支持任意角度色散与波阻抗匹配 TFSF（`Plane::oblique`，4-点三次 Lagrange 插值）。这里未实现三维结构、各向异性及实物馈电结构。

采用 [Apache-2.0](LICENSE)。依赖及标准库声明见 [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES)。
