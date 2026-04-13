// 系统总体设计：矢量图见 diagrams.typ 与 figures/（Excalidraw 导出，与 Core.scala 划分一致）
#import "diagrams.typ": system-fig-core-overview

#let system-design-part = [
  = 系统总体设计

  == 设计目标与约束

  *功能目标*方面，本章所述系统以 *NZEA* 仓库中已闭合的 RTL 为对象：在 RISC-V 基线整数路径上，按需启用标准 *M* 扩展与自定义 *WJCUS0*，使小型全连接网络推理以独立功能单元形式接入既有乱序流水线；推理所需权重驻留片上存储、由专用指令与内部状态机驱动，与通用 load/store 及整数运算在同一套重命名与提交框架下交织执行。*正确性约束*上，实现须保持架构可见状态按程序顺序提交、异常与 CSR 更新在提交点精确可见——自定义指令与访存亦不例外，从而与顺序机语义一致，便于软件与验证对接#[@Hennessy2019CACM]。

  *工程约束*方面，描述对象限定为 Chisel 3 生成的可综合子集：同一 `Core` 与 `Top` 既可通过 Verilator 与 C/C++ 测试平台回归，也可在 Yosys 等流程中作为宏单元接入片内互连；本文只根据只读源码归纳结构与数据流，不修改工程文件、亦不断言未在 `Core` 中例化的可选路径（如配置项中预留的向量相关参数）。

  == 顶层模块与集成方式

  顶层 `Top` 将「处理器核」与「片外/主机侧世界」的边界固定在两套互斥封装上，由 `NzeaConfig.platform`（`sim` 与 `yosys`）择一实例化。*仿真路径*下，`Core` 的取指端口、数据端口与提交消息分别经 `IbusDpiBridge`、`DbusDpiBridge`、`CommitDpiBridge` 导出为 DPI：C/C++ 侧可实现周期近似或事务化的存储器与设备模型，并在同一进程中观测提交序与重定向，适合搭建指令级或联合软件回归。*综合路径*下，上述信号直接以 `ibus`、`dbus`、`commit_msg` 形式暴露，便于在 SoC 中挂接 ROM/SRAM 控制器、一致性互连或封装为黑盒；核内微架构与时序边界不因桥接方式而改变。

  两种封装共享同一份 `Core` RTL，避免「仿真一套、综合另一套」的分叉；差异仅在于 IO 是否经过 DPI 适配，有利于保持功能等价与验证口径统一。下列 Chisel 风格伪代码与 `Top.scala` 中 `config.platform` 分支一致，抽象掉包名与位宽细节，仅突出「Yosys 暴露核口 / 其余走 DPI」的分化。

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

  `Core` 将乱序前端、整数执行簇、访存子系统与退休路径显式划分，并在模块边界上固定握手与冲刷语义。前端为三级流水衔接：`IFU` 产出译码输入；`IDU` 完成指令展开与译码字段；`ISU` 在重命名后向 `IntegerIssueQueue` 投送微操作，并同时完成 ROB 入队与 LSQ 登记与资源分配。发射侧 `IntegerIssueQueue` 按就绪条件与端口约束向 `IntegerExecutionCluster` 多路发射；执行簇汇聚 ALU、分支与预测更新、乘除、地址生成、系统类指令以及自定义 `NNU` 等，其输出与 `MemUnit` 的访存结果一并汇入 `WBU`，再写回 `Prf`。`MemUnit` 与 `LSQ` 负责把 load/store 请求按序语义与 ROB 访存接口对齐，使乱序执行下的存储器行为仍可在提交点界定。

  寄存器堆侧，`Prf` 为发射与提交提供多路读口；执行结果经一级旁路进入发射队列，提交路径上则与 `Commit` 读口合并，减少提交窗口内的 RAW 暴露。退休路径上，`ROB` 与 `Commit` 协同产生按序提交与冲刷信号：`Commit` 在误预测或异常时给出重定向 PC，`IFU` 据此更新取指流；分支预测表项的更新由整数簇中分支单元回写。`CsrFile` 对执行阶段提供 CSR 读数据，但 *写回* 仅绑定在 ROB 提交有效时，使被冲刷指令不会污染架构 CSR。

  #figure(
    system-fig-core-overview,
    caption: [NZEA 处理器核内部模块划分与数据通路关系],
  ) <system-core-overview>

  @fig:system-core-overview 以块状示意上述划分与主要前向数据流：自左至右为取指—译码—重命名/发射队列，向下汇入整数执行簇与访存聚合，底部为物理寄存器与 CSR，右下为提交与写回。译码阶段将每条静态指令映射到 `Fu` 类型及子操作码，执行簇按该映射实例化对应通路；多周期或独占型单元（如乘除、`NNU`）在 ROB 项挂起直至结果就绪，与单周期 ALU 一样经统一写回口进入 `Prf`，并由旁路网络向前端就绪逻辑反馈。

  == 配置参数与默认规模

  结构深度、分支预测表规模与 ISA 字符串等由 `NzeaConfig` 单点描述，在 Chisel 中经 `implicit config: NzeaConfig` 注入 `Core`、`Top` 及译码表生成逻辑，避免常量散落。`isa` 解析为 `IsaConfig` 后，决定默认是否包含 *M* 扩展、`hasWjcus0`、以及 `xlen` 等；再由 `robDepth` 等推出 `effectiveLsBufferDepth`、`lsqIdWidth`、`iqDepth` 等派生量，使缓冲深度与重命名宽度匹配。功能单元端口数（发射宽度、写回口数、ROB 访问口等）由 `FuConfig` 与扩展集合共同约束，与队列深度一并构成可调的面积—性能参数。下表列出常用字段的默认值。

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

  在 `IsaConfig.hasWjcus0` 为真时，前端译码表追加 **三条** 神经网络相关指令，同属 RISC-V 预留的 *custom-0* 类：7 位操作码固定为 `0001011`（与手册中自定义槽约定一致#[@Waterman2019RISCV]）。指令命名、机器编码与仿真器 *remu* 之 `OP_WJCUS0`、MNIST 内联汇编路径一一对齐，便于二进制与波形联合调试。译码输出功能类型为 `Fu.NNU`，微操作携带 `NnOp` 三分支；`fu_op` 在硬件上取 **0、1、2 的顺序枚举**（`LoadAct` / `Start` / `Load`），以避免与其它功能单元共享窄位字段时，把 `Load` 误截断为 `LoadAct` 而导致 **不写回 GPR** 一类静默错误（源码中对此有专门说明）。

  三条指令在**软件可见行为**上的分工如下：`NN_LOAD_ACT` 把宿主准备好的量化像素流写入 NNU 内部 `inputAct`；`NN_START` 在参数与激活就绪后启动片上多周期推理状态机；`NN_LOAD` 在推理完成路径上按下标读回某一维 logit 并写入整数寄存器堆，供后续标量代码参与比较或后处理。均经乱序核统一分配物理寄存器、入 ROB、按序提交，与整数/访存指令在同一精确异常模型下交织执行。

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

  综上，系统总体设计在顶层区分仿真 DPI 与综合暴露总线（见@lst:system-top-platform）；核内为典型乱序微架构流水线，CSR 提交点与自定义 NNU 共用 ROB 语义；WJCUS0 三条指令驱动片上权重 SRAM 与多阶段推理数据通路，参数与指令编码由 `NzeaConfig` 与译码表统一约束。@fig:system-core-overview 与 @tbl:system-params、@tbl:wjcus0、@lst:system-nnu-fsm 分别对应结构、规模与指令—行为映射，便于后文展开实现与验证。
]
