// 本科生毕业论文编译入口：配置见 config.typ；前言见 front-matter.typ；正文见 body.typ
#import "../../lib.typ": documentclass, indent
#import "config.typ": thesis-config
#import "front-matter.typ": render-front-matter
#import "body.typ": render-body

#let (
  // 布局函数
  twoside,
  doc,
  preface,
  mainmatter,
  appendix,
  // 页面函数
  fonts-display-page,
  cover,
  decl-page,
  abstract,
  abstract-en,
  bilingual-bibliography,
  outline-page,
  notation,
  acknowledgement,
) = documentclass(
  ..thesis-config,
)

// 文稿设置
#show: doc

#render-front-matter(
  cover,
  decl-page,
  preface,
  outline-page,
  abstract,
)

// 正文（一级标题默认会 weak 分页；本科多章连续书写时通常不需要，故关闭）
#show: mainmatter.with(heading-pagebreak: (false, false))

#render-body(
  twoside,
  bilingual-bibliography,
  acknowledgement,
  abstract-en,
  appendix,
)
