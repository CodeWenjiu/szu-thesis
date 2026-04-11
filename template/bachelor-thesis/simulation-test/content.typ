// 第五节：MNIST 仿真测试程序（对应 remu/remu_app/mnist）
#import "diagrams.typ": sim-fig-waveform, sim-fig-instr-control

#let simulation-test-part = [
  = 仿真测试程序设计

  本章说明 *MNIST* 功能测试与性能统计程序在 *remu* 仿真框架中的组织方式；推理侧基准与评测口径亦可对照社区标准化工作#[@MLCommons2024Inference]。工程路径为 `remu/remu_app/mnist`（Rust，`#![no_std]`），与处理器侧 WJCUS0 编码及权重布局对齐。除程序结构外，本节给出基于**仿真统计的指令数、周期数与 IPC** 的对比结果（同一测试负载下，开启与关闭自定义加速各跑一轮）；该指标直接来自仿真器对 RTL 的推进，**优于**单独使用宿主机墙钟或 `mtime` 差值来讨论加速比。需要说明的是：应用层 `run_benchmark` 中 *CLINT `mtime`* 读数仍反映**仿真环境的时间推进**，与宿主机调度相关，**不等价于**流片后在固定主频下的真实 wall-clock；若需「每秒推理次数」类口径，应在明确主频假设下由 `cycle_count` 折算。

  == 工程与目录结构

  该 crate 名为 `remu_app_mnist`，依赖同仓库的 `remu_hal`（入口、UART、`mtime`、堆初始化等）与 `remu_macro`（模块组织）。编译时 `build.rs` 扫描 `test_images/` 下所有 `.bin` 测试样本，生成 `embedded_images.rs`，将字节嵌入可执行文件，供板上或仿真中无需文件系统即可跑固定用例。`binarys/` 存放三层全连接权重的二进制（供纯软件推理路径 `include_bytes!`）；测试图样本为带标签头的原始字节流。

  #figure(
    table(
      columns: (1.2fr, 2.3fr),
      align: (left, left),
      table.header([*路径/文件*], [*作用*]),
      [`Cargo.toml` / `build.rs`], [crate 元数据；构建时嵌入 `test_images/*.bin`],
      [`src/main.rs`], [入口：选择推理后端、调用 `run_benchmark` 与 `test`],
      [`src/inference/mod.rs`], [公共 trait `MnistInference`、嵌入图常量、基准与归一化],
      [`src/inference/cus0.rs` / `cus0_asm.rs`], [WJCUS0 路径：内联汇编发 `NN_*` 指令序列],
      [`src/inference/weighted.rs`], [RV32IM 基线：嵌入权重矩阵的整型推理],
      [`test_images/`], [嵌入用测试图 `saved_image_*.bin`],
      [`binarys/fc*_weight.bin`], [软件路径所用 FC 权重],
    ),
    caption: [`remu_app_mnist` 工程内容概览],
  ) <sim-tbl-layout>

  各组件职责亦可对照 @tbl:sim-tbl-layout 查阅。

  == 推理后端与切换方式

  两种实现均实现同一 trait `MnistInference`：核心为 `infer(&[u8]) -> usize`，输入为 784 字节灰度图，输出为 0–9 类别索引。输入像素先经 `normalize_and_quantize_input` 与软件路径一致的 INT8 量化，以保证可比性。

  *纯软件路径*（`WeightedInference`）在链接时嵌入 `binarys` 中 `fc1/2/3_weight.bin`，在 CPU 上完成三层矩阵乘加与定标，作为 **RV32IM** 能力基线。*自定义指令路径*（`Cus0Inference`）不携带权重矩阵，依赖仿真器/设备在 `OP_WJCUS0` 下与 RTL 一致的权重与 NNU 行为；`infer` 在完成归一化后调用 `cus0_asm::emit_pipeline`：对 784 个像素依次发射 `NN_LOAD_ACT`，再发 `NN_START`，最后对 10 个 logit 下标各发一次 `NN_LOAD` 读回 GPR。除汇编层的发射顺序外，还可借助仿真器配套的 **debugger / 单步与寄存器视图**核对：执行完成后，**写回级**是否对约定目标寄存器（或调试接口暴露的 PRF 别名）写入预期数据——例如某条 `NN_LOAD` 在仿真器中完成取指—译码—执行并**写回**后，对应 GPR 中的值应与 NNU `logits` 中该下标一致。调试器反汇编行若出现 `disasm: ???` 一类占位，**所指即为本文实现的 WJCUS0 自定义指令**：反汇编由通用库 *Capstone*（此处为 v5）承担，其指令表仅覆盖标准 RISC-V 已定义编码，**不包含**本设计在自定义槽中的操作码与功能域，因而无法还原合法助记符，显示为未知属预期现象，**并不表示**仿真器译码错误或指令未执行；可与指令机器码及 `cus0_asm` 源语句交叉对照。 @fig:sim-instr-sequence 给出 `NN_LOAD_ACT` 与 `NN_LOAD` 两例在调试界面中的节选，用于说明**仿真器确实执行自定义指令并完成寄存器更新**。

  #figure(
    sim-fig-instr-control,
    caption: [仿真调试器中 WJCUS0 指令执行与写回节选：左为 `NN_LOAD_ACT`，右为 `NN_LOAD`；反汇编 `???` 来自 Capstone 未覆盖自定义编码],
  ) <sim-instr-sequence>

  `main.rs` 中通过 `type Engine = Cus0Inference`（或 `WeightedInference`）**编译期二选一**切换后端，无需运行时分支。

  == 基准与功能测试流程

  `run_benchmark` 对首张嵌入图做 `WARMUP_ITERATIONS` 次预热，再在 `BENCHMARK_ITERATIONS`（默认 10）次推理上统计 `read_mtime()` 差值，打印总 tick、单次推理 tick、按 `MTIME_TICK_HZ` 换算的推理率、以及按三层 MAC 总数估算的 `MACs per mtime tick`。`test` 则遍历全部嵌入图，解析真实标签并与 `infer` 结果比对，输出准确率。

  下列代码摘录展示入口与后端类型别名。

  #figure(
    ```rust
    // src/main.rs（摘录）
    type Engine = crate::inference::Cus0Inference; // 或 WeightedInference

    #[entry]
    fn main() -> ! {
        unsafe { remu_hal::init() };
        let infer = Engine::new();
        infer.run_benchmark();
        infer.test();
        exit_success()
    }
    ```,
    caption: [MNIST 应用入口与后端选择],
  ) <sim-lst-main>

  == 仿真周期级 Benchmark 结果

  在相同 MNIST 推理负载下，分别编译 **`Cus0Inference`（WJCUS0 / NNU 加速）** 与 **`WeightedInference`（纯 RV32IM 软件基线）**，在 RTL 仿真中统计 retired 指令数、仿真周期数及 IPC。结果如下表；其中 *cycle_count* 为完成该次基准所推进的**仿真周期**，可直接用于比较两种实现的快慢（周期越少越好）。

  #figure(
    table(
      columns: (1.35fr, 1.1fr, 1.25fr, 0.85fr),
      align: (left, right, right, right),
      table.header([*配置*], [*inst\_count*], [*cycle\_count*], [*ipc*]),
      [WJCUS0 加速（`Cus0Inference`）], [3292822], [9366566], [0.3516],
      [RV32IM 基线（`WeightedInference`）], [43388065], [50202048], [0.8643],
    ),
    caption: [MNIST 单轮推理仿真统计（指令数 / 周期数 / IPC；数据来源：仿真器输出）],
  ) <sim-tbl-benchmark>

  由 @tbl:sim-tbl-benchmark 可知，开启 WJCUS0 后，完成同一推理所需的**仿真周期**由约 $5.02 times 10^7$ 降至约 $9.37 times 10^6$，周期比约为
  $
  50202048 / 9366566 approx 5.36,
  $
  即约 **5.4 倍**的周期级加速（在「一次完整推理、同一仿真环境」前提下）。指令条数由约 $4.34 times 10^7$ 降至约 $3.29 times 10^6$，说明大量矩阵运算被折叠为少量自定义指令与 NNU 内部多周期执行，动态指令数显著减少。

  *IPC* 在加速路径上反而低于软件基线（0.35 对 0.86），这与**微架构语义**一致：单条自定义指令在流水线中可能对应多拍退休、或 NNU 以多周期独占执行，统计上「每周期完成的指令条数」未必升高；**评价吞吐应以 cycle\_count 为主**，不宜仅凭 IPC 判断自定义扩展是否有效。同一仿真中截取的关键波形见 @fig:sim-waveform，可与上表中的周期统计对照阅读。

  #figure(
    sim-fig-waveform,
    caption: [MNIST 推理路径 RTL 仿真波形（关键信号节选）],
  ) <sim-waveform>

  == 逻辑综合与硬件资源

  除功能仿真与周期统计外，本文对顶层 `Top`（含 `riscv32i` + `wjcus0` 扩展的乱序核）做了 **RTL 综合**，以给出可流片实现语境下的面积与静态时序量级。综合工具链为 *Yosys*：RTL 经 elaboration 与 `stat` 后，映射至 **ICScsprout 55** 配套标准单元库 *ics55\_LLSC\_H7CL* 的 **typ / tt** 工艺角 Liberty（`ics55_LLSC_H7CL_typ_tt_1p2_25_nldm.lib`，1.2 V、25 °C，**NLDM** 时序模型）；组合优化与工艺映射阶段由 **ABC** 在工程默认的约 **500 MHz** 时钟目标下完成。

  需要强调的是：当前流程**仅绑定标准单元时序库**，**未**将设计中的 `SyncReadMem`（含 NNU 权重表）映射为 **SRAM 宏**；在 Yosys 默认策略下，此类存储多被展开为**寄存器堆式**实现，面积与功耗相对「SRAM 宏 + 外围译码」的 ASIC 实现会**显著偏大**。若在 **FPGA** 上部署，综合器通常会将大规模存储映射为 **BRAM**，算术部件映射为 **DSP/进位链** 等硬宏，故在同等 RTL 抽象下，**面积、速度与功耗（PPA）往往优于本报告所反映的「纯标准单元 + 寄存器仿存储」结果**；因此 @tbl:sim-tbl-synth-area 与 @tbl:sim-tbl-synth-timing 应理解为 **ASIC 标准单元流** 的参考基线，而非 FPGA 下界。

  #figure(
    table(
      columns: (1.45fr, 1.15fr, 1.9fr),
      align: (left, right, left),
      table.header([*项目*], [*数值*], [*说明*]),
      [顶层模块], [`Top`], [Yosys `stat` 层次展开后统计],
      [等效标准单元实例数], [$929719$], [flatten 后单元计数],
      [顶层芯片面积], [$1.4158 times 10^6$], [Liberty 报告面积单位，与 ics55 库一致],
      [时序单元面积占比], [$12.58%$], [DFF 等时序元件占顶层面积比例],
      [NNU 子模块面积], [$1.2456 times 10^6$], [含 `fc1W`/`fc2W`/`fc3W` 权重展开；约占顶层 $approx 88%$],
      [NNU 等效单元实例数], [$838972$], [面积主要来源为权重与并行点积数据通路],
      [NNU 时序单元面积占比], [$9.85%$], [其余多为组合逻辑],
    ),
    caption: [Yosys 综合后硬件资源摘要（`synth_stat.txt`）],
  ) <sim-tbl-synth-area>

  静态时序在读取同一套 Liberty 与 `Top.netlist.v` 后，对主时钟 `core_clock` 做 **setup / hold** 检查。在约 **500 MHz**（周期约 $2.0$ ns）的默认约束下，**setup 未收敛**：最差路径 slack 约 $-1.43$ ns，出现在 NNU `inputAct` 相关寄存器链路上；报告中的频域换算列给出约 **292 MHz** 的量级，**仅作阅读 `Top.rpt` 时的辅助**，正式主频需以完整签核（角点、连线负载、时钟树等）为准。@tbl:sim-tbl-synth-timing 摘录 `Top.rpt` 中与主时钟相关的指标。

  #figure(
    table(
      columns: (1.5fr, 1.2fr, 1.9fr),
      align: (left, right, left),
      table.header([*项目*], [*数值*], [*说明*]),
      [主时钟], [`core_clock`], [与处理器核同源],
      [约束目标], [约 $500$ MHz], [ABC 映射/优化默认；周期约 $2.0$ ns],
      [Setup WNS], [约 $-1.43$ ns], [最差路径位于 NNU `inputAct` 寄存器],
      [Setup TNS], [约 $-1.42 times 10^4$ ns], [未收敛时总负裕量],
      [报告换算频率（示意）], [约 $292$ MHz], [`Top.rpt` 中对应最差路径 *Freq* 列],
    ),
    caption: [静态时序摘要（`Top.rpt`，typ/tt 角）],
  ) <sim-tbl-synth-timing>

  == 小结

  本节概括了 MNIST 仿真测试程序的构建方式（嵌入图与权重、双后端 trait、内联汇编指令序列）与基准调用关系，并给出了**基于仿真周期与指令计数**的对比：WJCUS0 路径在周期数上相对 RV32IM 软件基线约 **5.4×** 加速；调试器侧对自定义指令译码与写回的核对见 @fig:sim-instr-sequence，RTL 关键信号波形见 @fig:sim-waveform。逻辑综合与 STA 表明（@tbl:sim-tbl-synth-area、@tbl:sim-tbl-synth-timing）：在「标准单元 + 寄存器型存储」假设下 NNU 占面积主体，且当前 500 MHz 目标下 setup 仍需后续优化；若目标为 FPGA 或带 SRAM 宏的 ASIC，PPA 预期优于本报告基线。后续若报告「实时推理延迟」或「帧率」，建议在固定目标主频下由 `cycle_count` 换算，并与签核时序一并说明。

]

