// 第四章：NNU 实现；矢量图见 diagrams.typ 与 figures/（Excalidraw 导出）
#import "diagrams.typ": nnu-fig-fc-pipeline, nnu-fig-fsm, nnu-fig-hw-structure

#let nnu-impl-part = [
  = 神经网络加速单元实现

  本章仅围绕 *NNU* 模块展开：说明其面向 MNIST 规模全连接网络的层次与形状、片上权重组织、推理过程的状态划分与多周期流水，以及定点缩放与量化子阶段；全连接结构与定点推理在加速器研究中属于典型的基准形态#[@Sze2022Survey; @Chen2016Eyeriss]。**软件接口**依赖 *WJCUS0* 中三条指令：`NN_LOAD_ACT` 流式写入 784 维 `inputAct`，`NN_START` 触发片上推理，`NN_LOAD` 按 `rs1` 下标读取 logits 至 `rd`；助记符、格式、操作数与 GPR 写回约定见「系统总体设计」@tbl:wjcus0，`NnInput` 与流水线的对接在 @fig:nnu-hw-structure 中概括。处理器核其余部件及总线关系已在第三章说明，此处不再重复。

  == 硬件模块结构

  @fig:nnu-hw-structure 展示了 NNU 在 RTL 中的层次划分：对外为 `PipeIO(NnInput)` 输入、`PipeIO(PrfWriteBundle)` 写回与 `Valid(RobEntryStateUpdate)` 完成握手；片内以四态顶层状态机与 `inferPhase`（0…8）及 `rowDotLatch`、`quantStage`、`macWriteStage` 等子阶段寄存器协同推进；三层 `SyncReadMem` 按行读出与并行点积宽度对齐的权重向量，与 `inputAct`、`fc1Act`、`fc2Act` 等激活寄存器配合；点积树、`macWriteStage` 下的 Q16 定标与 `quantStage` 下的饱和量化构成主数据通路；`sDone` 时与 ROB 及结果读取路径衔接。下文先按张量形状与存储命名说明网络拓扑，再分节展开权重初始化、指令语义与推理子阶段。

  #figure(
    nnu-fig-hw-structure,
    caption: [NNU 硬件模块结构与数据通路],
  ) <nnu-hw-structure>

  == 网络结构与计算路径

  实现采用三层全连接：第一层 $784 times 256$，第二层 $256 times 128$，第三层 $128 times 10$，即输入为 $28 times 28$ 灰度像素展平向量，输出为 10 类 logits。激活在层间采用 ReLU 方案（实现中以饱和与量化写回字节激活）；层内完成向量—矩阵行乘加后，经 Q16 定点缩放将累加结果映射到后续阶段可用的动态范围。@fig:nnu-fc-pipeline 概括各层形状与权重/激活寄存器在命名上的对应关系；@tbl:nnu-sram 给出 `NnuSramDims` 中的静态尺度。

  #figure(
    nnu-fig-fc-pipeline,
    caption: [三层全连接与片上存储命名],
  ) <nnu-fc-pipeline>

  #figure(
    table(
      columns: (1.1fr, 1fr, 1fr, 1.2fr),
      align: (center, center, center, left),
      table.header([*层*], [*输出行数*], [*列宽（与并行点积一致）*], [*深度（元素个数）*]),
      [FC1], [`256`], [`784`], [`Fc1Depth = 200704`],
      [FC2], [`128`], [`256`], [`Fc2Depth = 32768`],
      [FC3], [`10`], [`128`], [`Fc3Depth = 1280`],
    ),
    caption: [`NnuSramDims` 权重表形状],
  ) <nnu-sram>

  == 权重存储与初始化

  各层权重分别实例化为 `SyncReadMem`：`fc1W`、`fc2W`、`fc3W` 的深度与行宽与上表一致；一行对应一次行向点积所需的全部权重，读端口宽度与 `Vec(Fc*Cols, UInt(8.W))` 对齐。综合时通过 `loadMemoryFromFile` 以 Hex 格式载入。下列代码展示维度对象、存储声明与初始化方式。

  #figure(
    ```scala
    object NnuSramDims {
      val Fc1Rows = 256; val Fc1Cols = 784
      val Fc2Rows = 128; val Fc2Cols = 256
      val Fc3Rows = 10;  val Fc3Cols = 128
      val Fc1Depth: Int = Fc1Rows * Fc1Cols
      val Fc2Depth: Int = Fc2Rows * Fc2Cols
      val Fc3Depth: Int = Fc3Rows * Fc3Cols
    }

    val (fc1MemPath, fc2MemPath, fc3MemPath) = MnistRemuWeightBin.syncReadMemInitFilePaths
    val fc1W = SyncReadMem(NnuSramDims.Fc1Rows, Vec(NnuSramDims.Fc1Cols, UInt(8.W)))
    loadMemoryFromFile(fc1W, fc1MemPath, MemoryLoadFileType.Hex)
    // fc2W / fc3W 同理；scaleQ16Fc* 取自 MnistRemuWeightBin
    ```,
    caption: [权重 `SyncReadMem` 与 hex 初始化],
  ) <nnu-lst-mem>

  中间激活与输出置于寄存向量：`inputAct`（784×8 bit）供 FC1 行点积；`fc1Out`/`fc2Out` 为 32 bit 有符号累加，`fc1Act`/`fc2Act` 为 8 bit 量化激活；`logits`（10×32 bit）为最终输出。

  == 主状态与指令语义（模块内）

  模块入口 `NnInput` 中的 `nnOp` 与 @tbl:wjcus0 中 `NnOp` 列一一对应；架构寄存器侧的操作数在发射时已解析为 `rs1`/`rs2` 及写回地址 `p_rd`（由重命名提供），与表中「操作数（架构约定）」列一致。`NnOp` 在模块内解释为 `LoadAct`、`Start`、`Load` 三种枚举（须为 0、1、2 连续编码，与译码 `fu_op` 位宽及掩码一致）。顶层状态机为 `sIdle`、`sLoadActStore`、`sInfer`、`sDone`；@fig:nnu-fsm 给出主迁移关系，细节以 RTL 为准。

  #figure(
    nnu-fig-fsm,
    caption: [NNU 顶层状态迁移],
  ) <nnu-fsm>

  #figure(
    ```scala
    object NnOp extends chisel3.ChiselEnum {
      val LoadAct = Value  // 写 inputAct
      val Start   = Value  // 进入 sInfer，inferPhase := 0
      val Load    = Value  // 从 logits 取回
    }

    val sIdle :: sLoadActStore :: sInfer :: sDone :: Nil = chisel3.util.Enum(4)
    val state = RegInit(sIdle)
    ```,
    caption: [`NnOp` 与四态枚举],
  ) <nnu-lst-nnop>

  *装载*路径在合法下标处把 `rs2` 低 8 bit 写入 `inputAct`；*启动*路径清零行号、`inferPhase` 与 `rowDotLatch` 等后进入 `sInfer`；*取回*路径按 `rs1` 夹紧到 $[0,9]$ 选取 `logits` 元素并进入完成握手。`io.out.flush` 有效时回到 `sIdle` 并清子阶段寄存器。

  == 推理阶段与并行 MAC

  `inferPhase` 取值 0…8，源码注释中依次对应：FC1 行点积与定标、通道内最大值、移位、按元素量化（多拍）、FC2 行点积、…、FC3 行点积等子阶段。@tbl:nnu-infer-phase 归纳各相位在文中的角色；实现中在 `inferPhase` 为 0、4、8 时对 `fc1W`/`fc2W`/`fc3W` 发起行读，并与 `rowDotLatch` 配合对齐 `SyncReadMem` 读延迟与点积累加。

  #figure(
    table(
      columns: (0.55fr, 2.45fr),
      align: (center, left),
      table.header([*`inferPhase`*], [*摘要*]),
      [`0`], [FC1 行点积；配合 `macWriteStage` 做 Q16 乘与 `>> 16` 写 `fc1Out`],
      [`1`–`3`], [通道内 max、移位、量化子序列（`quantStage` 等，多拍/元素）],
      [`4`], [FC2 行点积与定标，写 `fc2Out`],
      [`5`–`7`], [同层间：max、移位、量化],
      [`8`], [FC3 行点积；写 `logits`],
    ),
    caption: [`inferPhase` 与高层子步骤对应],
  ) <nnu-infer-phase>

  行 MAC 完成后，`macWriteStage` 将累加与 `scaleQ16Fc*` 相乘并右移 16 位；量化阶段对中间值饱和到 8 bit 再写入 `fc*Act`。下列摘录展示 `inferPhase` 注释与关键寄存器定义，便于与上表对照阅读。

  #figure(
    ```scala
    /** 0=FC1 row dot (+2 cyc scale), 1=max, 2=shift, 3=quant (4 cyc/elem),
     *  4=FC2 row dot, 5=max, 6=shift, 7=quant, 8=FC3 row dot */
    val inferPhase = Reg(UInt(4.W))

    /** false = issue SyncReadMem row read; true = dot + kick scale */
    val rowDotLatch = RegInit(false.B)

    /** Quant for phase 3 / 7: 0=read … 3=write act */
    val quantStage = RegInit(0.U(2.W))
    /** After row dot: 1=mul reg, 2=`>>16` + write fc*Out/logits */
    val macWriteStage = RegInit(0.U(2.W))
    ```,
    caption: [推理子阶段寄存器与注释（摘自 `NNU.scala`）],
  ) <nnu-lst-phase-regs>

  综上，NNU 在模块内部将「参数表 + 多周期控制 + 定点算术」封装为固定拓扑的推理数据通路：权重只读驻留片上存储，控制逻辑按 `inferPhase` 与子阶段寄存器推进；本章通过 @fig:nnu-hw-structure、@fig:nnu-fc-pipeline、@fig:nnu-fsm、@tbl:nnu-sram、@tbl:nnu-infer-phase 及若干代码摘录概括实现要点；周期级行为以 RTL 为准。
]
