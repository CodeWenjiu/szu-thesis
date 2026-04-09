// 致谢页
#import "../utils/custom-cuti.typ": *
#import "../utils/style.typ": 字体, 字号
#import "../utils/invisible-heading.typ": invisible-heading

#let acknowledgement(
  // documentclass 传入参数
  anonymous: false,
  twoside: false,
  // 其他参数
  title: "致谢",
  outlined: true,
  body,
) = {
  show: show-cn-fakebold
  if (not anonymous) {
    pagebreak(weak: true, to: if twoside { "odd" })
    // 可见标题：小四黑体加粗居中；目录条目由下方 invisible-heading（outline-only + hide）提供，不占版心
    align(center)[
      #text(font: "SimHei", size: 字号.小四, weight: "bold")[#title]
    ]
    set par(leading: 0.5em, spacing: 1em, justify: true)
    text(font: "SimSun", size: 字号.五号)[#body]
    invisible-heading(level: 1, outlined: outlined, title)
  }
}
