// 英文摘要：关键词与正文（与中文摘要页版式一致；由 body 传入 abstract-en）



#let abstract-en-keywords = (

  "RISC-V",

  "out-of-order processor",

  "custom instructions",

  "neural network inference",

  "MNIST",

)



#let abstract-en-body = [
  To meet the demands on energy efficiency and verification cost for neural-network inference under resource constraints, this thesis closes the loop of *extended ISA*, *out-of-order microarchitecture*, and *on-chip weight storage* on the RISC-V baseline ISA (RV32IM+Zicsr): only three custom instructions (WJCUS0) are defined; parameters of a fully-connected MNIST network are fixed in on-chip SRAM, and inference-related computation is carried out by dedicated datapaths and lightweight control under a fixed data layout. Unlike a typical host--accelerator heterogeneous setup, we emphasize on-chip integration and a minimal instruction surface, and attach equal importance to how the out-of-order core---through reservation-station scheduling, branch prediction, and register renaming---supplies parallelism and a low-stall execution environment for the custom instructions.

  The thesis presents related technology and ISA background, overall system and top-level partitioning, the NNU module datapath and control, and the organization of the `remu_app_mnist` simulation test program. On top of functional correctness, cycle-level speedups over a pure RV32IM software baseline are reported to validate the custom-instruction path on the proposed processor. The final chapter summarizes the work and briefly contrasts it with general-purpose parallel extensions such as RVV and matrix-style extensions, and discusses possible follow-up work.

]


