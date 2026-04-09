// 正文起：从「导论」至附录；模板示例中的图片路径相对本文件，使用 ../images 指向 template/images
// 引言单独维护于 intro/ 子目录（正文见 intro/content.typ，矢量图见 intro/diagrams.typ，位图见 intro/assets/）
// 相关技术介绍单独维护于 related-tech/ 子目录（正文见 related-tech/content.typ，矢量图见 related-tech/diagrams.typ）
// i-figured：#figure/#table 上的标签写 <myname>，正文引用写 @fig:myname / @tbl:myname / @lst:myname；勿写成 <fig:myname>（会变成 fig:fig:myname，题注与 @ 引用编号不一致）。本科生正文下图、表、代码块与公式均为全文连续编号；硕士博士模板仍为分章编号。
#import "intro/content.typ": intro-part
#import "related-tech/content.typ": related-tech-part
#import "system-design/content.typ": system-design-part
#import "nnu-impl/content.typ": nnu-impl-part
#import "simulation-test/content.typ": simulation-test-part
#import "conclusion/content.typ": conclusion-part

#let render-body(
  twoside,
  bilingual-bibliography,
  acknowledgement,
  abstract-en,
  appendix,
) = [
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
    感谢 NJU-LUG，感谢 NJUThesis LaTeX 模板。
  ]

  #if twoside {
    pagebreak() + " "
  }

  #abstract-en(
    keywords: ("Dummy", "Keywords", "Here", "It Is"),
  )[
    English abstract
  ]

  #show: appendix

  = 关于XXX的自查表

  == 附录子标题

  === 附录子子标题

  附录内容，这里也可以加入图片，例如@fig:appendix-img。

  #figure(
    image("../images/szu-logo-black.svg", width: 20%),
    caption: [图片测试],
  ) <appendix-img>
]
