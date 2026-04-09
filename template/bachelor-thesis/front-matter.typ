// 封面、声明、目录、中英文摘要前置等（插图目录 / 表格目录默认关闭，见下方说明）

#let render-front-matter(
  cover,
  decl-page,
  preface,
  outline-page,
) = [
  // 字体展示测试页
  // #fonts-display-page()
  #cover()
  #decl-page()
  #show: preface
  #outline-page()
  // 中文摘要已移至正文 mainmatter 首页（引言之前），与目录分页、页码体系分离；见 body.typ
  // 插图目录、表格目录：在 main.typ 中已从 render-front-matter 调用处移除。
  // 若需要，可恢复为传入 list-of-figures、list-of-tables 并在下方调用 #list-of-figures()、#list-of-tables()
  // 符号表（可选）
  // #notation[ ... ]
]
