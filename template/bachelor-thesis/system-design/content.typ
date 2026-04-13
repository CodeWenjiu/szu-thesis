// 系统总体设计：矢量图见 diagrams.typ 与 figures/（Excalidraw 导出，与 Core.scala 划分一致）
#import "diagrams.typ": system-fig-core-overview

#let system-design-part = [
  = 系统总体设计

  == 设计目标与约束

  *功能层面*，本章将解剖开源仓库 *NZEA* 中已经闭环的 RTL 代码。在 RV32IM 的基础上，系统不仅可按需开启标准的乘除（*M*）扩展，更关键的是融入了我们自定义的 *WJCUS0* 扩展。借此，一个专为小型全连接网络设计的加速器被封装成独立的计算单元，自然地集成至原有的乱序流水线中。神经网络的大规模权重数据全被保留在片上存储中，每逢推理启动，专用的状态机和这几条扩展指令就会接管全局。值得一提的是，该定制单元并非游离于系统之外，它产生的计算结果必须与常规的访存或整数运算一样，严格走同一套重命名和提交流程。也就是说，*正确性约束*必须得到严格保证：所有对架构状态的修改、异常触发以及 CSR 的变动，都必须严格遵守程序规定的先后顺序，在最后提交时才精确可见。自定义指令的加入绝不能打破这种顺序机语义，否则将导致后期的软件生态与验证对比复杂化#[@Hennessy2019CACM]。

  *工程层面*，本章的探讨严格界定在那些可以被 Chisel 3 转化为 Verilog 的可综合代码域内。无论是仿真还是流片，核心（`Core`）与顶层（`Top`）的设计都是同一份代码：在 Verilator 或 C/C++ 平台上执行的测试用例，和在 Yosys 综合工具中接入互连总线的网表，均基于相同的逻辑。在行文中，我们将忠实于当前代码库展现的实际架构和数据走向，既不对工程代码做任何臆想的改动，也不去描述那些仅在配置表中预留了占位符、却未被实例化的功能（例如向量扩展相关的闲置代码）。

  == 顶层模块与集成方式

  在这个架构中，顶层 `Top` 起到了桥梁的作用。它利用配置项 `NzeaConfig.platform` 来决定处理器核心（`Core`）与外部世界的接口方式：即 `sim`（仿真）或 `yosys`（综合）。*当处于仿真模式时*，核心的取指、数据交互以及指令退休消息，会被包裹在 `IbusDpiBridge`、`DbusDpiBridge` 以及 `CommitDpiBridge` 等 DPI 封装内导出。这样，C/C++ 测试平台便可轻松接入具有近似物理周期的存储模型，并在同一进程中精确监控指令的提交与流水线重定向，非常适合深度的软硬协同验证。*一旦切入综合模式*，上述 DPI 封装将被移除，所有信号（`ibus`、`dbus`、`commit_msg`）直接暴露，以对接真实的 ROM/SRAM 控制器或片内总线协议。此设计将外围适配逻辑统一集中于顶层。

  无论外部接口如何调整，其内部实例化的 `Core` RTL 代码始终只有一份。这从根本上避免了仿真与综合代码不一致的问题，确保了功能验证与最终物理实现的绝对等效。下面这段基于 `Top.scala` 的伪代码，虽然省略了部分位宽与包名引用，但清晰地展示了这种“综合时直接暴露总线，仿真时使用 DPI 封装”的二元策略。

  #figure(
    ```scala
    class TopSketch(implicit config: NzeaConfig) extends Module {
      val addrW = config.width
      val dataW = config.width
      val core = Module(new Core)

      config.platform match {
        case SynthPlatform.Yosys =>
          val ibus = IO(chiselTypeOf(core.io.ibus))
          val dbus = IO(chiselTypeOf(core.io.dbus))
          val commit_msg = IO(Output(Valid(new retire.CommitMsg)))
          ibus <> core.io.ibus
          dbus <> core.io.dbus
          commit_msg := core.io.commit_msg
        case _ =>
          val ib = Module(new IbusDpiBridge(addrW, dataW, core.io.ibus.userWidth))
          val db = Module(new DbusDpiBridge(addrW, dataW, core.io.dbus.userWidth))
          val cb = Module(new CommitDpiBridge)
          core.io.ibus <> ib.io.bus
          core.io.dbus <> db.io.bus
          cb.io.commit_msg := core.io.commit_msg
      }
    }
    ```,
    caption: [顶层 `Top` 在仿真与综合平台下的封装分支],
  ) <system-top-platform>

  == 处理器核总体结构

  在模块划分上，`Core` 被明确划分为四大块：乱序前端、整数执行簇、访存子系统以及退休回收路径，各边界间的握手与冲刷协议均得到了严格定义。前端由三级流水线构成：`IFU` 负责取入指令；`IDU` 负责将机器码解析为译码标志位；最后由 `ISU` 接管，在完成寄存器重命名操作后，一边向 `IntegerIssueQueue`（发射队列）投送微操作，一边在 ROB（重排序缓冲）和 LSQ（加载/存储队列）中分配资源。当指令在发射队列中准备好操作数并满足端口约束时，便会被发射至 `IntegerExecutionCluster`。这个执行簇不仅包含常规的 ALU、分支处理、乘除法和地址计算单元，还专门集成了本文设计的神经网络加速器 `NNU`。各个单元计算产生的结果，连同 `MemUnit` 读取的数据，最终均汇总至 `WBU` 进行写回，并准确写入物理寄存器堆 `Prf` 中。而 `MemUnit` 与 `LSQ` 的核心作用，是严格地将所有乱序执行的 load/store 请求重新排序，以确保架构状态在提交时刻保持一致。

  在寄存器堆方面，`Prf` 必须同时支持来自发射端与提交端的多次并发读取；最新产生的数据则通过一级旁路网直接转发至发射队列；如果在指令退休时产生数据，该旁路还能与 `Commit` 阶段的读端口合并，从而最大限度地掩盖由数据依赖（RAW）引起的流水线停顿。在流水线的尾端，`ROB` 与 `Commit` 模块共同控制着按序提交的最终环节。一旦发生分支预测错误或程序抛出异常，`Commit` 会立即提供正确的重定向 PC，促使前端 `IFU` 重新取指；至于预测错误的具体状态，则由整数簇中的分支单元在执行完成后负责更新预测表。此外，控制与状态寄存器 `CsrFile` 虽然对执行阶段提供读端口，但其写入权限被严格绑定于 ROB 的提交信号上。这种保守的设计确保了任何被中途冲刷的指令均无法对架构状态造成任何影响。

  #figure(
    system-fig-core-overview,
    caption: [NZEA 处理器核内部模块划分与数据通路关系],
  ) <system-core-overview>

  @fig:system-core-overview 用功能块直观展示了上述前向数据流的走向：从左至右，指令依次经过取指、译码、重命名并进入发射队列；随后向下分流，分别进入执行簇和访存子系统中并行执行；画面底部则表示物理寄存器和 CSR 接收写回结果；右下角则负责处理指令最终的提交与写回操作。在译码级，每条静态指令会被精确映射到相应的功能模块（`Fu`）标识，执行簇即依赖该标识激活对应的运算通路。需要指出的是，像乘除法或是 `NNU` 等具有长延迟或独占资源特性的单元，将在 ROB 中挂起直至执行完成，随后才与单周期 ALU 一样，通过统一的写回端口写入 `Prf`，并利用旁路向后续指令广播就绪状态。

  == 配置参数与默认规模

  结构深度、分支预测表大小以及拟启用的 ISA 扩展等参数，本工程避免了使用硬编码，而是统一集中于 `NzeaConfig` 配置类中。在 Chisel 源码中，该配置对象通过 `implicit config: NzeaConfig` 传递至 `Core`、`Top` 以及译码映射逻辑。以 `isa` 字段为例，其被解析为 `IsaConfig` 对象后，决定了核心是否支持标准的 *M* 扩展、是否开启 `hasWjcus0`，并定义了处理器的 `xlen` 位宽。随后，框架会依次依据 `robDepth` 等计算出诸如 `effectiveLsBufferDepth`、`lsqIdWidth` 以及 `iqDepth` 等相关衍生参数，以保证缓存深度与重命名位宽的匹配。至于执行簇中各种功能单元的具体参数（如发射口宽度、写回通道数量以及是否需要 ROB 访问端口等），则统一由 `FuConfig` 与扩展清单共同约束。这些配置与队列深度的结合，构成了系统在面积和性能之间进行平衡的调节参数。下表汇总了这套配置中的主要默认值。

  #figure(
    table(
      columns: (1.2fr, 1.3fr, 2.2fr),
      align: (left, left, left),
      table.header([*参数*], [*默认值*], [*含义*]),
      [`debug`], [`false`], [是否启用调试相关端口],
      [`synthPlatform`], [`"sim"`], [仿真或 Yosys 综合外围选择],
      [`isa`], [`"riscv32i"`], [ISA 字符串，可含标准扩展与 WJCUS0 等],
      [`defaultPc`], [`0x8000_0000`], [复位后程序计数器],
      [`robDepth`], [`16`], [ROB 项数（最大在飞指令规模）],
      [`issueQueueDepth`], [`8`], [整数发射队列深度],
      [`prfDepth`], [`64`], [物理寄存器堆项数（重命名目标）],
      [`vlen` / `vrfDepth` / `viqDepth`], [`128` / `64` / `8`], [向量相关占位参数；当前 `Core` 实例为标量整数路径],
      [`phtSize`], [`64`], [模式历史表项数（2 的幂）],
      [`btbSize`], [`16`], [分支目标缓冲项数（2 的幂）],
    ),
    caption: [NZEA 默认配置参数],
  ) <system-params>

  == 自定义扩展 WJCUS0 与 NNU

  在 `IsaConfig.hasWjcus0` 为真时，前端译码表追加 **三条** 神经网络相关指令。这三条指令均采用了 RISC-V 规范中预留给用户的 *custom-0* 编码空间：7 位操作码固定于 `0001011`（与官方手册中的自定义槽约定一致#[@Waterman2019RISCV]）。此外，其助记符命名、机器编码，与外部仿真器 *remu* 中的 `OP_WJCUS0` 宏以及 MNIST 测试例中的内联汇编逻辑，均保持高度一致。这种设计在后期进行二进制与波形的联合调试时，有效避免了软硬件视角的混淆。在译码管线末端，这三条指令会被分配 `Fu.NNU` 的功能标识，其微操作序列中包含特有的 `NnOp` 标志位。在 RTL 层面，`fu_op` 字段被严格限制为 **0、1、2 这三个连续的枚举值**（分别对应 `LoadAct`、`Start` 以及 `Load`）。此种设计的考量在于，若采用非连续的稀疏枚举，当其与其他功能单元共用一段窄位域时，位域截断极易将 `Load` 错误解码为 `LoadAct`，从而导致原本应当**写回 GPR** 的数据丢失。此类静默错误会大幅增加排错难度（相关源码中对此亦有专门的注释说明）。

  在**软件层面**，这三条指令的分工非常明确：首先，通过一系列 `NN_LOAD_ACT` 指令将主机端量化好的像素流，依次写入 NNU 内部的 `inputAct` 寄存器中；当参数与输入数据准备就绪后，`NN_START` 指令将触发并激活片上多周期的推理状态机；待推理链路运算完成后，最后一条 `NN_LOAD` 指令根据给定的下标，将对应维度的 logit 结果读取至整数寄存器堆中，供后续标量程序进行比较或后处理。这三条指令均需经过乱序核的标准流程：分配物理寄存器、进入 ROB 分配条目，最终按序退休。它们与常规的整数或访存指令共同执行，并受同一套精确异常规则的约束。

  #figure(
    table(
      columns: (1fr, 0.55fr, 1.55fr, 0.75fr, 1.6fr),
      align: (left, center, left, center, left),
      table.header([*助记符*], [*格式*], [*操作数（架构约定）*], [*NnOp*], [*作用与 GPR 写回*]),
      [`NN_LOAD_ACT`], [R], [`rs1`：像素下标（$0 dots 783$）；`rs2`：像素字节（取低 8 位）], [`LoadAct`], [合法下标时写 `inputAct`；**不写回** GPR],
      [`NN_START`], [I], [不读 `rs1`/`rs2`；机器码与 remu 约定字 `0x0000100b` 一致], [`Start`], [清零行号与子阶段后进入推理；**不写回** GPR],
      [`NN_LOAD`], [I], [`rs1`：logit 下标（RTL 夹紧到 $0 dots 9$）；`rd`：目标寄存器], [`Load`], [读 `logits` 元素；**写回** `rd`（经重命名至 PRF）],
    ),
    caption: [WJCUS0 三条自定义指令：格式、操作数与写回],
  ) <wjcus0>

  `NNU` 模块以三层全连接（MNIST 规模：`784→256→128→10`）组织权重：每层权重置于 `SyncReadMem`，由 hex 文件初始化；行方向并行读取后与激活做点积与定标，中间经 ReLU 与量化子序列；顶层用有限状态机区分空闲、装载激活、推理与完成写回，并用 `inferPhase` 等多组子计数器驱动多周期流水阶段（如行点积与 `SyncReadMem` 读延迟对齐、`quantStage` / `macWriteStage` 等）。冲刷时回到空闲态。

  #figure(
    ```scala
    class NnuControlSketch extends Module {
      val io = IO(new Bundle {
        val in  = Flipped(new PipeIO(new NnInput(robIdWidth, prfAddrWidth)))
        val out = new PipeIO(new PrfWriteBundle(prfAddrWidth))
      })

      val sIdle :: sLoadActStore :: sInfer :: sDone :: Nil = Enum(4)
      val state = RegInit(sIdle)
      val inferPhase = Reg(UInt(4.W))   // 0..8: FC1/FC2/FC3 pipeline phases
      val rowDotLatch = RegInit(false.B) // pipelines SyncReadMem row read vs MAC

      when(io.out.flush) {
        state := sIdle
        inferPhase := 0.U
        rowDotLatch := false.B
        // reset quantStage, macWriteStage, ...
      }.elsewhen(io.in.fire && state === sIdle) {
        switch(io.in.bits.nnOp) {
          is(NnOp.LoadAct) { state := sLoadActStore }
          is(NnOp.Start)   { state := sInfer; inferPhase := 0.U }
          is(NnOp.Load)    { /* latch result word after inference completes */ }
        }
      }.elsewhen(state === sLoadActStore) {
        // stream image bytes from memory into inputAct Vec(784, UInt(8.W))
      }.elsewhen(state === sInfer) {
        // inferPhase drives: row dot + Q16 scale, per-channel max/shift,
        // quant substages, then FC2/FC3; rowDotLatch aligns 2-cycle MAC
        // with SyncReadMem read latency
      }.elsewhen(state === sDone) {
        // drive io.out valid with logits / result; rob_access completes uop
      }
    }
    ```,
    caption: [NNU 控制通路],
  ) <system-nnu-fsm>

  综上所述，本章详细分析的本套系统设计，不仅在顶层通过条件实例化的方式分离了仿真 DPI 与综合总线（如 @lst:system-top-platform 所示）；在核心内部更是构建了一条乱序微架构管线，使 CSR 的提交逻辑与自定义 NNU 严格共用同一套 ROB 语义。至于 WJCUS0 的三条指令，则作为驱动片上权重 SRAM 以及多阶段推理数据通路的触发条件。所有的参数规模和编码表，均受到 `NzeaConfig` 和统一译码表的严格约束。结合 @fig:system-core-overview 展现的宏大架构，加之 @tbl:system-params 里的规模参数、@tbl:wjcus0 里的指令契约以及 @lst:system-nnu-fsm 呈现的控制映射，这套软硬一体的架构骨架已搭建完毕，为后文详细阐述的具体实现与原型验证，奠定了坚实的基础。
]
