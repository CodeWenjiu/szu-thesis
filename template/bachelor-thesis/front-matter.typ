// 封面、声明、目录、中英文摘要前置、图表目录等

#let render-front-matter(
  cover,
  decl-page,
  preface,
  outline-page,
  abstract,
  list-of-figures,
  list-of-tables,
) = [
  // 字体展示测试页
  // #fonts-display-page()
  #cover()
  #decl-page()
  #show: preface
  #outline-page()
  #abstract(
    keywords: ("我", "就是", "测试用", "关键词"),
  )[
    中文摘要
  ]
  #list-of-figures()
  #list-of-tables()
  // 符号表（可选）
  // #notation[ ... ]
]
