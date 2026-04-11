// 第五章仿真测试：图见 figures/（替换同名文件即可更新）
/// RTL 仿真关键信号波形（用户提供的 PNG）
#let sim-fig-waveform = image("figures/sim-wave-form.png", width: 100%)

/// 调试器中 WJCUS0：NN_LOAD_ACT 与 NN_LOAD 截图（并排）
#let sim-fig-instr-control = grid(
  columns: (1fr, 1fr),
  column-gutter: 0.65em,
  image("figures/sim-instr-sequence-NN_LOAD_ACT.png", width: 100%),
  image("figures/sim-instr-sequence-NN_LOAD.png", width: 100%),
)
