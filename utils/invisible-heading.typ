// 用于创建一个不可见的标题，用于给 outline 加上短标题。
// 须配合 mainmatter 中对 <outline-only> 的 hide 处理，否则全局 show heading 仍会加段前段后与一级分页。
#let invisible-heading(..args) = {
  [#heading(numbering: none, ..args) <outline-only>]
}
