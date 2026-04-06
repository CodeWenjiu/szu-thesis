// 正文起：从「导论」至附录；模板示例中的图片路径相对本文件，使用 ../images 指向 template/images
// 引言单独维护于 intro/ 子目录（正文见 intro/content.typ，矢量图见 intro/diagrams.typ，位图见 intro/assets/）
// 相关技术介绍单独维护于 related-tech/ 子目录（正文见 related-tech/content.typ，矢量图见 related-tech/diagrams.typ）
#import "intro/content.typ": intro-part
#import "related-tech/content.typ": related-tech-part

#let render-body(
  twoside,
  bilingual-bibliography,
  acknowledgement,
  abstract-en,
  appendix,
) = [
  #intro-part

  #related-tech-part

  == 列表

  === 无序列表

  - 无序列表项一
  - 无序列表项二
    - 无序子列表项一
    - 无序子列表项二

  === 有序列表

  + 有序列表项一
  + 有序列表项二
    + 有序子列表项一
    + 有序子列表项二

  === 术语列表

  / 术语一: 术语解释
  / 术语二: 术语解释

  == 图表

  引用@tbl:timing，引用@tbl:timing-tlt，以及@fig:nju-logo。引用图表时，表格和图片分别需要加上 `tbl:`和`fig:` 前缀才能正常显示编号。

  #align(center, (
    stack(dir: ltr)[
      #figure(
        table(
          align: center + horizon,
          columns: 4,
          [t], [1], [2], [3],
          [y], [0.3s], [0.4s], [0.8s],
        ),
        caption: [常规表],
      ) <timing>
    ][
      #h(50pt)
    ][
      #figure(
        table(
          columns: 4,
          stroke: none,
          table.hline(),
          [t], [1], [2], [3],
          table.hline(stroke: .5pt),
          [y], [0.3s], [0.4s], [0.8s],
          table.hline(),
        ),
        caption: [三线表],
      ) <timing-tlt>
    ]
  ))

  #figure(
    image("../images/szu-logo-black.svg", width: 20%),
    caption: [图片测试],
  ) <nju-logo>

  #figure(
    image("../images/szu-logo-black.svg", width: 20%),
    caption: [图片测试],
  ) <nju-logo1>

  == 数学公式

  可以像 Markdown 一样写行内公式 $x + y$，以及带编号的行间公式：

  $ phi.alt := (1 + sqrt(5)) / 2 $ <ratio>

  引用数学公式需要加上 `eqt:` 前缀，则由@eqt:ratio，我们有：

  $ F_n = floor(1 / sqrt(5) phi.alt^n) $

  我们也可以通过 `<->` 标签来标识该行间公式不需要编号

  $ y = integral_1^2 x^2 dif x $ <->

  而后续数学公式仍然能正常编号。

  $ F_n = floor(1 / sqrt(5) phi.alt^n) $

  == 参考文献

  可以像这样引用参考文献：专著#[@Hennessy2017CA]与会议论文#[@Jouppi2017TPU]。

  == 代码块

  代码块支持语法高亮。引用时需要加上 `lst:` @lst:code

  #figure(
    ```py
    def add(x, y):
      return x + y
    ```,
    caption: [代码块],
  ) <code>


  = 正　文

  == 正文子标题

  === 正文子子标题

  正文内容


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
