// 本科生论文：信息、参考文献路径等（编译入口见 main.typ）
#let thesis-config = (
  twoside: false, // 双面模式，会加入空白页，便于打印
  // 你会发现 Typst 有许多警告，这是因为 modern-szu-thesis 加入了很多不必要的 fallback 字体
  // 你可以自定义字体消除警告，先英文字体后中文字体，应传入「宋体」、「黑体」、「楷体」、「仿宋」、「等宽」
  // fonts: (楷体: (name: "Times New Roman", covers: "latin-in-cjk"), "FZKai-Z03S")),
  info: (
    title: ("基于 RISC-V 的", "AI加速指令处理器实现"),
    title-en: "Implementation of AI Acceleration Instruction Processor Based on RISC-V",
    grade: "2022",
    student-id: "2022280542",
    author: "林锦晖",
    author-en: "Jinhui Lin",
    department: "电子与信息工程学院",
    department-en: "School of Electronic and Information Engineering",
    major: "电子信息工程",
    major-en: "Electronic Information Engineering",
    supervisor: ("钟世达 ", "副教授"),
    supervisor-en: "Professor Zhong Shida",
    // supervisor-ii: ("王五", "副教授"),
    // supervisor-ii-en: "Professor My Supervisor",
    submit-date: datetime.today(),
  ),
  bibliography: bibliography.with("../ref.bib"),
)
