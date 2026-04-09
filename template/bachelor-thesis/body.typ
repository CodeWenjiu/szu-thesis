// 正文起：中文摘要（mainmatter 首页）→ 各章 → 参考文献等；图片路径相对本文件可用 ../images
// 引言单独维护于 intro/ 子目录（正文见 intro/content.typ，矢量图见 intro/diagrams.typ，位图见 intro/assets/）
// 相关技术介绍单独维护于 related-tech/ 子目录（正文见 related-tech/content.typ，矢量图见 related-tech/diagrams.typ）
// i-figured：#figure/#table 上的标签写 <myname>，正文引用写 @fig:myname / @tbl:myname / @lst:myname；勿写成 <fig:myname>（会变成 fig:fig:myname，题注与 @ 引用编号不一致）。本科生正文下图、表、代码块与公式均为全文连续编号；硕士博士模板仍为分章编号。
#import "intro/content.typ": intro-part
#import "related-tech/content.typ": related-tech-part
#import "system-design/content.typ": system-design-part
#import "nnu-impl/content.typ": nnu-impl-part
#import "simulation-test/content.typ": simulation-test-part
#import "conclusion/content.typ": conclusion-part
#import "abstract-cn.typ": abstract-cn-keywords, abstract-cn-body
#import "abstract-en.typ": abstract-en-keywords, abstract-en-body

#let render-body(
  twoside,
  bilingual-bibliography,
  acknowledgement,
  abstract-en,
  appendix,
  abstract,
) = [
  // 目录（罗马页码）结束后换页，正文从下一页起记为阿拉伯页码第 1 页
  #pagebreak()
  // 中文摘要：置于正文首页，在引言之前
  #abstract(
    keywords: abstract-cn-keywords,
    skip-leading-pagebreak: true,
    outlined: true,
  )[
    #abstract-cn-body
  ]

  #intro-part

  #related-tech-part

  #system-design-part

  #nnu-impl-part

  #simulation-test-part

  #conclusion-part

  // 手动分页
  #if twoside {
    pagebreak() + " "
  }

  #bilingual-bibliography(full: true) <refs>

  #acknowledgement[
    本科四年的学习生涯在忙碌与充实中接近尾声，毕业设计作为本科阶段的一次系统训练，使本人得以在文献阅读、方案论证、工程实现与论文写作等方面得到较完整的锻炼。本文从选题到定稿，离不开诸多师长与同窗的关心与帮助，在此谨致谢忱。

    首先衷心感谢导师钟世达教授。钟老师在课题方向上给予了清晰指引，在处理器微架构与验证等关键环节多次组织讨论、审阅阶段性材料，并对论文结构与表述提出细致修改意见。导师严谨的治学态度与务实的工程视角，使本人在分析问题、拆解任务与撰写技术文档等方面获益良多。

    感谢深圳大学电子与信息工程学院各位任课教师，在本科阶段系统讲授专业基础与核心课程，为本人完成本课题所需的计算机体系结构、数字电路与嵌入式等相关知识打下了基础。感谢学院教务与实验教学相关老师在选课、实验安排与答辩组织等事务中的辛勤付出。

    感谢实验室与课题组同学在仿真环境配置、波形与日志分析、工具链使用与资料检索中给予的帮助与讨论；感谢同窗好友在学业与生活上的鼓励与包容。与大家的交流使本人在遇到困难时能够及时调整节奏、少走弯路。

    感谢家人在求学期间的理解、支持与默默付出，使本人能够安心投入课程学习与毕业设计工作。

    限于作者时间与水平，文中仍难免存在疏漏与不足之处，恳请各位老师批评指正。
  ]

  #if twoside {
    pagebreak() + " "
  }

  #abstract-en(
    keywords: abstract-en-keywords,
    outlined: true,
  )[
    #abstract-en-body
  ]

  #show: appendix

]
