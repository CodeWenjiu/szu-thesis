#import "../utils/custom-cuti.typ": *
#import "../utils/style.typ": 字体, 字号
#import "../utils/invisible-heading.typ": invisible-heading
#import "../utils/text-config.typ": *

// 本科生英文摘要页：标题小二 Times New Roman 加粗；无学院/学号行；摘要与关键词五号 Times New Roman
#let bachelor-abstract-en(
  anonymous: false,
  twoside: false,
  fonts: (:),
  info: (:),
  keywords: (),
  outline-title: "Abstract(Key words)",
  outlined: false,
  skip-leading-pagebreak: false,
  anonymous-info-keys: ("author-en", "supervisor-en", "supervisor-ii-en"),
  leading: bachelor-leading,
  spacing: bachelor-spacing,
  body,
) = {
  fonts = 字体 + fonts
  info = (
    (title-en: "SZU Thesis Template",)
      + info
  )

  if type(info.title-en) == str {
    info.title-en = info.title-en.split("\n")
  }

  let info-value(key, body) = {
    if (not anonymous or (key not in anonymous-info-keys)) {
      body
    }
  }

  let tnr = "Times New Roman"

  [
    #show: show-cn-fakebold
    #if not skip-leading-pagebreak {
      pagebreak(weak: true, to: if twoside { "odd" })
    }
    #set text(..bachelor-text-set)
    #set par(leading: leading, spacing: spacing, justify: true)
    #show heading: it => {}

    #invisible-heading(level: 1, outlined: outlined, outline-title)

    // 标题上方：小四一行空白（含行距）
    #{
      set text(size: 字号.小四)
      v(1em + bachelor-leading)
    }

    #set par(spacing: 0pt)
    #align(center)[
      #set text(size: 字号.小二, font: tnr, weight: "bold")
      #info-value("title-en", (("",) + info.title-en).sum())
    ]
    #v(0.5em)
    #set par(spacing: spacing)

    #set par(leading: 0.5em, spacing: 1em, justify: true)
    #strong[
      #set text(size: 字号.小四, font: tnr, weight: "bold")
    【Abstract】] #[
      #set text(size: 字号.五号, font: tnr)
      #body
    ]

    #v(1em)

    #strong[
      #set text(size: 字号.小四, font: tnr, weight: "bold")
    【Keywords】] #[
      #set text(size: 字号.五号, font: tnr)
      #(("",) + keywords.intersperse("; ")).sum()
    ]
  ]
}
